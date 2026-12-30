-- Financeiro da Igreja: instalação completa do banco.
-- Gerado por supabase/gerar-instalar.sh a partir de supabase/migrations/. Não edite à mão.
-- Supabase > SQL Editor > colar tudo > Run. Rode uma única vez, num projeto novo.

begin;

-- ====================================================================
-- migrations/20261024000100_nucleo.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 1 · 001 núcleo
-- Organizações, unidades, perfis, vínculos, convites, funções de autorização e auditoria.
-- Regras: dinheiro sempre em centavos (bigint); toda tabela exposta tem RLS.

create schema if not exists app;
comment on schema app is 'Funções internas de autorização e regras financeiras. Não exposto pela API.';
grant usage on schema app to authenticated;

-- ---------------------------------------------------------------- tipos
create type public.member_role as enum ('admin', 'tesoureiro', 'operador', 'aprovador', 'auditor', 'lideranca');
create type public.account_kind as enum ('banco', 'carteira_digital', 'caixa_fisico', 'outra');
create type public.account_provider as enum ('mercado_pago', 'cora', 'pagbank', 'manual');
create type public.ledger_kind as enum ('ativo', 'receita', 'despesa', 'patrimonio', 'transitoria');
create type public.category_kind as enum ('receita', 'despesa');
create type public.entry_kind as enum ('saldo_inicial', 'receita', 'despesa', 'transferencia', 'ajuste', 'estorno', 'reclassificacao');
create type public.entry_status as enum ('confirmado', 'estornado');
create type public.entry_origin as enum ('manual', 'caixa', 'importacao', 'integracao', 'sistema');

-- ---------------------------------------------------------------- organizações
create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 160),
  legal_name text,
  document text,                          -- CNPJ, só números
  timezone text not null default 'America/Recife',
  logo_path text,                         -- caminho no bucket privado "identidade"
  require_mfa boolean not null default true,
  is_demo boolean not null default false, -- dados demonstrativos ficam marcados
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id)
);
comment on column public.organizations.require_mfa is 'Quando verdadeiro, admin e tesoureiro só escrevem com sessão MFA (aal2).';

create function app.check_timezone() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = new.timezone) then
    raise exception 'Fuso horário inválido: %', new.timezone using errcode = '22023';
  end if;
  return new;
end $$;

create trigger organizations_timezone before insert or update of timezone on public.organizations
  for each row execute function app.check_timezone();

create table public.units (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  parent_id uuid,
  name text not null check (length(trim(name)) between 2 and 120),
  kind text not null default 'sede' check (kind in ('sede', 'congregacao', 'outra')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, name),
  foreign key (organization_id, parent_id) references public.units (organization_id, id)
);

-- ---------------------------------------------------------------- pessoas
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  full_name text,
  email text,
  created_at timestamptz not null default now()
);

create function app.handle_new_user() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles (id, full_name, email)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', split_part(new.email, '@', 1)), lower(new.email))
  on conflict (id) do nothing;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function app.handle_new_user();

create table public.memberships (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  user_id uuid not null references auth.users (id) on delete cascade,
  role public.member_role not null,
  unit_id uuid,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  unique (organization_id, user_id),
  foreign key (organization_id, unit_id) references public.units (organization_id, id)
);
create index memberships_user_idx on public.memberships (user_id) where is_active;

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  email text not null check (email = lower(email) and email like '%_@_%'),
  role public.member_role not null,
  invited_by uuid not null references auth.users (id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_at timestamptz,
  accepted_by uuid references auth.users (id),
  revoked_at timestamptz
);
create unique index invitations_open_unique on public.invitations (organization_id, email)
  where accepted_at is null and revoked_at is null;

-- ---------------------------------------------------------------- autorização
-- Todas as funções abaixo leem o JWT da requisição (auth.uid / auth.jwt).

create function app.current_role_in(p_org uuid) returns public.member_role
language sql stable security definer set search_path = '' as $$
  select m.role from public.memberships m
  where m.organization_id = p_org and m.user_id = auth.uid() and m.is_active
$$;

create function app.is_member(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.current_role_in(p_org) is not null
$$;

create function app.has_role(p_org uuid, p_roles public.member_role[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app.current_role_in(p_org) = any (p_roles), false)
$$;

-- MFA: perfis privilegiados (admin, tesoureiro) precisam de aal2 quando a organização exige.
create function app.mfa_satisfied(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when app.current_role_in(p_org) not in ('admin', 'tesoureiro') then true
    when not (select o.require_mfa from public.organizations o where o.id = p_org) then true
    else coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
  end
$$;

-- Pode escrever com um dos papéis informados (inclui checagem de MFA).
create function app.can(p_org uuid, p_roles public.member_role[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.has_role(p_org, p_roles) and app.mfa_satisfied(p_org)
$$;

-- Versão que interrompe com mensagem clara, usada dentro das funções financeiras.
create function app.require(p_org uuid, p_roles public.member_role[]) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000';
  end if;
  if not app.has_role(p_org, p_roles) then
    raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501';
  end if;
  if not app.mfa_satisfied(p_org) then
    raise exception 'Esta ação exige verificação em duas etapas (MFA).' using errcode = '42501';
  end if;
end $$;

create function app.org_today(p_org uuid) returns date
language sql stable security definer set search_path = '' as $$
  select (now() at time zone o.timezone)::date from public.organizations o where o.id = p_org
$$;

-- Papéis que escrevem lançamentos e os que administram cadastros.
create function app.roles_operate() returns public.member_role[] language sql immutable as $$
  select array['admin', 'tesoureiro', 'operador']::public.member_role[] $$;
create function app.roles_manage() returns public.member_role[] language sql immutable as $$
  select array['admin', 'tesoureiro']::public.member_role[] $$;
create function app.roles_sensitive_read() returns public.member_role[] language sql immutable as $$
  select array['admin', 'tesoureiro', 'auditor']::public.member_role[] $$;

-- ---------------------------------------------------------------- auditoria
create table public.audit_log (
  id bigint generated always as identity primary key,
  organization_id uuid references public.organizations (id) on delete restrict,
  occurred_at timestamptz not null default now(),
  actor_id uuid,
  action text not null,
  table_name text not null,
  record_id uuid,
  old_data jsonb,
  new_data jsonb,
  reason text
);
create index audit_log_org_idx on public.audit_log (organization_id, occurred_at desc);
create index audit_log_record_idx on public.audit_log (record_id);

-- Campos sensíveis nunca vão para a auditoria.
create function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    else p_row
  end
$$;

create function app.audit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_old jsonb := case when tg_op in ('UPDATE', 'DELETE') then to_jsonb(old) end;
  v_new jsonb := case when tg_op in ('INSERT', 'UPDATE') then to_jsonb(new) end;
  v_org uuid;
begin
  v_org := coalesce((v_new ->> 'organization_id')::uuid, (v_old ->> 'organization_id')::uuid);
  if tg_table_name = 'organizations' then
    v_org := coalesce((v_new ->> 'id')::uuid, (v_old ->> 'id')::uuid);
  end if;
  insert into public.audit_log (organization_id, actor_id, action, table_name, record_id, old_data, new_data, reason)
  values (
    v_org, auth.uid(), lower(tg_op), tg_table_name,
    coalesce((v_new ->> 'id')::uuid, (v_old ->> 'id')::uuid),
    app.redact(tg_table_name, v_old), app.redact(tg_table_name, v_new),
    nullif(current_setting('app.audit_reason', true), '')
  );
  return coalesce(new, old);
end $$;

create function app.forbid_change() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'Registro imutável: % não permite %.', tg_table_name, lower(tg_op) using errcode = '42501';
end $$;

create trigger audit_log_immutable before update or delete on public.audit_log
  for each row execute function app.forbid_change();

create trigger audit_organizations after insert or update or delete on public.organizations
  for each row execute function app.audit();
create trigger audit_units after insert or update or delete on public.units
  for each row execute function app.audit();
create trigger audit_memberships after insert or update or delete on public.memberships
  for each row execute function app.audit();
create trigger audit_invitations after insert or update or delete on public.invitations
  for each row execute function app.audit();

-- ---------------------------------------------------------------- RLS
alter table public.organizations enable row level security;
alter table public.units enable row level security;
alter table public.profiles enable row level security;
alter table public.memberships enable row level security;
alter table public.invitations enable row level security;
alter table public.audit_log enable row level security;

create policy organizations_select on public.organizations for select to authenticated
  using (app.is_member(id));
create policy organizations_update on public.organizations for update to authenticated
  using (app.can(id, array['admin']::public.member_role[]))
  with check (app.can(id, array['admin']::public.member_role[]));

create policy units_select on public.units for select to authenticated
  using (app.is_member(organization_id));
create policy units_insert on public.units for insert to authenticated
  with check (app.can(organization_id, app.roles_manage()));
create policy units_update on public.units for update to authenticated
  using (app.can(organization_id, app.roles_manage()))
  with check (app.can(organization_id, app.roles_manage()));

-- Perfil: a própria pessoa, ou quem divide uma organização com ela.
create policy profiles_select on public.profiles for select to authenticated
  using (
    id = auth.uid() or exists (
      select 1 from public.memberships mine
      join public.memberships theirs on theirs.organization_id = mine.organization_id
      where mine.user_id = auth.uid() and mine.is_active and theirs.user_id = profiles.id
    )
  );
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- Vínculos: visíveis aos membros; alteração só pelas funções (ninguém edita o próprio papel).
create policy memberships_select on public.memberships for select to authenticated
  using (user_id = auth.uid() or app.is_member(organization_id));

create policy invitations_select on public.invitations for select to authenticated
  using (app.has_role(organization_id, array['admin']::public.member_role[]));

create policy audit_log_select on public.audit_log for select to authenticated
  using (app.can(organization_id, app.roles_sensitive_read()));

-- e-mail só pode ser alterado pela própria pessoa e não muda o vínculo
revoke update on public.profiles from authenticated;
grant update (full_name) on public.profiles to authenticated;

-- Defesa em profundidade: o papel anônimo não lê nenhuma tabela do sistema.
revoke all on all tables in schema public from anon;
alter default privileges in schema public revoke all on tables from anon;
revoke execute on all functions in schema app from public, anon;
alter default privileges in schema app revoke execute on functions from public, anon;
grant execute on all functions in schema app to authenticated;

-- ====================================================================
-- migrations/20261024000200_cadastros.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 1 · 002 cadastros
-- Contas financeiras, plano do razão, categorias, dimensões, contatos, doadores, formas de pagamento,
-- criação da organização e gestão de membros.

-- ---------------------------------------------------------------- contas financeiras
create table public.financial_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  unit_id uuid,
  name text not null check (length(trim(name)) between 2 and 80),
  kind public.account_kind not null,
  provider public.account_provider not null default 'manual',
  institution text,                 -- nome do banco/instituição
  account_hint text,                -- ex.: final 1234 (nunca o número completo)
  opening_date date not null,
  color text check (color ~ '^#[0-9a-fA-F]{6}$'),
  is_active boolean not null default true,
  notes text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  unique (organization_id, id),
  unique (organization_id, name),
  foreign key (organization_id, unit_id) references public.units (organization_id, id)
);
comment on table public.financial_accounts is 'Conta bancária, carteira digital, caixa físico ou outra. O saldo é sempre calculado pelas partidas.';

-- ---------------------------------------------------------------- categorias
create table public.categories (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  parent_id uuid,
  kind public.category_kind not null,
  code text,
  name text not null check (length(trim(name)) between 2 and 80),
  system_code text,                 -- categorias usadas pelo sistema (ex.: diferença de caixa)
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, system_code),
  foreign key (organization_id, parent_id) references public.categories (organization_id, id)
);
create unique index categories_name_unique on public.categories
  (organization_id, kind, coalesce(parent_id, '00000000-0000-0000-0000-000000000000'::uuid), lower(name));

create function app.check_category_parent() returns trigger
language plpgsql set search_path = '' as $$
declare v_kind public.category_kind;
begin
  if new.parent_id is not null then
    if new.parent_id = new.id then
      raise exception 'Uma categoria não pode ser pai dela mesma.';
    end if;
    select kind into v_kind from public.categories where id = new.parent_id;
    if v_kind is distinct from new.kind then
      raise exception 'A categoria pai precisa ser do mesmo tipo (receita ou despesa).';
    end if;
  end if;
  if tg_op = 'UPDATE' and new.kind <> old.kind then
    raise exception 'O tipo de uma categoria não pode ser alterado depois de criada.';
  end if;
  if tg_op = 'UPDATE' and old.system_code is not null and new.system_code is distinct from old.system_code then
    raise exception 'Categoria do sistema não pode perder sua função.';
  end if;
  return new;
end $$;
create trigger categories_parent before insert or update on public.categories
  for each row execute function app.check_category_parent();

-- ---------------------------------------------------------------- dimensões
create table public.ministries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  unit_id uuid,
  name text not null check (length(trim(name)) between 2 and 80),
  kind text not null default 'ministerio' check (kind in ('ministerio', 'departamento')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, name),
  foreign key (organization_id, unit_id) references public.units (organization_id, id)
);

create table public.cost_centers (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  code text,
  name text not null check (length(trim(name)) between 2 and 80),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, name)
);

create table public.projects (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  name text not null check (length(trim(name)) between 2 and 80),
  kind text not null default 'projeto' check (kind in ('projeto', 'campanha', 'evento')),
  starts_on date,
  ends_on date,
  goal_cents bigint check (goal_cents is null or goal_cents > 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, name),
  check (ends_on is null or starts_on is null or ends_on >= starts_on)
);

create table public.funds (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  name text not null check (length(trim(name)) between 2 and 80),
  is_restricted boolean not null default true,
  description text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, name)
);
comment on column public.funds.is_restricted is 'Recurso vinculado: o saldo do fundo não aparece como recurso livre.';

create table public.payment_methods (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  name text not null check (length(trim(name)) between 2 and 40),
  is_active boolean not null default true,
  unique (organization_id, id),
  unique (organization_id, name)
);

create table public.contacts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  kind text not null default 'fornecedor' check (kind in ('fornecedor', 'favorecido', 'outro')),
  name text not null check (length(trim(name)) between 2 and 160),
  document text,
  pix_key text,
  email text,
  phone text,
  notes text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id)
);
create index contacts_name_idx on public.contacts (organization_id, lower(name));

-- Doadores identificados: acesso restrito, identificação sempre opcional.
create table public.donors (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  name text not null check (length(trim(name)) between 2 and 160),
  document text,
  email text,
  phone text,
  consent_at timestamptz,          -- consentimento para tratamento dos dados
  notes text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id)
);

-- ---------------------------------------------------------------- razão
create table public.ledger_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  kind public.ledger_kind not null,
  name text not null,
  financial_account_id uuid unique,
  category_id uuid unique,
  system_code text,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, system_code),
  foreign key (organization_id, financial_account_id) references public.financial_accounts (organization_id, id),
  foreign key (organization_id, category_id) references public.categories (organization_id, id),
  check (
    (kind = 'ativo' and financial_account_id is not null and category_id is null) or
    (kind in ('receita', 'despesa') and category_id is not null and financial_account_id is null) or
    (kind in ('patrimonio', 'transitoria') and system_code is not null and financial_account_id is null and category_id is null)
  )
);
comment on table public.ledger_accounts is 'Plano do razão, mantido pelo sistema: 1 conta de ativo por conta financeira, 1 de resultado por categoria e as contas de sistema.';

create function app.ledger_for_financial_account() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.ledger_accounts (organization_id, kind, name, financial_account_id)
  values (new.organization_id, 'ativo', new.name, new.id);
  return new;
end $$;
create trigger financial_accounts_ledger after insert on public.financial_accounts
  for each row execute function app.ledger_for_financial_account();

create function app.ledger_for_category() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.ledger_accounts (organization_id, kind, name, category_id)
  values (new.organization_id, new.kind::text::public.ledger_kind, new.name, new.id);
  return new;
end $$;
create trigger categories_ledger after insert on public.categories
  for each row execute function app.ledger_for_category();

create function app.sync_ledger_name() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.name is distinct from old.name then
    if tg_table_name = 'financial_accounts' then
      update public.ledger_accounts set name = new.name where financial_account_id = new.id;
    else
      update public.ledger_accounts set name = new.name where category_id = new.id;
    end if;
  end if;
  return new;
end $$;
create trigger financial_accounts_ledger_name after update of name on public.financial_accounts
  for each row execute function app.sync_ledger_name();
create trigger categories_ledger_name after update of name on public.categories
  for each row execute function app.sync_ledger_name();

-- O tipo e a data de abertura de uma conta não mudam depois de criada (o saldo inicial tem função própria).
create function app.check_financial_account_update() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.kind <> old.kind then
    raise exception 'O tipo da conta não pode ser alterado depois de criada.';
  end if;
  if new.opening_date <> old.opening_date then
    raise exception 'Use "Ajustar saldo inicial" para mudar a data de abertura.';
  end if;
  return new;
end $$;
create trigger financial_accounts_update before update on public.financial_accounts
  for each row execute function app.check_financial_account_update();

-- ---------------------------------------------------------------- auditoria e RLS
create trigger audit_financial_accounts after insert or update or delete on public.financial_accounts
  for each row execute function app.audit();
create trigger audit_categories after insert or update or delete on public.categories
  for each row execute function app.audit();
create trigger audit_ministries after insert or update or delete on public.ministries
  for each row execute function app.audit();
create trigger audit_cost_centers after insert or update or delete on public.cost_centers
  for each row execute function app.audit();
create trigger audit_projects after insert or update or delete on public.projects
  for each row execute function app.audit();
create trigger audit_funds after insert or update or delete on public.funds
  for each row execute function app.audit();
create trigger audit_payment_methods after insert or update or delete on public.payment_methods
  for each row execute function app.audit();
create trigger audit_contacts after insert or update or delete on public.contacts
  for each row execute function app.audit();
create trigger audit_donors after insert or update or delete on public.donors
  for each row execute function app.audit();

do $$
declare t text;
begin
  -- Cadastros comuns: membros leem; admin e tesoureiro (com MFA) criam e editam. Ninguém apaga: desative.
  foreach t in array array['financial_accounts', 'categories', 'ministries', 'cost_centers', 'projects', 'funds', 'payment_methods']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy %I on public.%I for select to authenticated using (app.is_member(organization_id))', t || '_select', t);
    execute format('create policy %I on public.%I for insert to authenticated with check (app.can(organization_id, app.roles_manage()))', t || '_insert', t);
    execute format('create policy %I on public.%I for update to authenticated using (app.can(organization_id, app.roles_manage())) with check (app.can(organization_id, app.roles_manage()))', t || '_update', t);
  end loop;
end $$;

-- Contatos (fornecedores/favorecidos): operadores também cadastram ao lançar despesa.
alter table public.contacts enable row level security;
create policy contacts_select on public.contacts for select to authenticated
  using (app.is_member(organization_id));
create policy contacts_insert on public.contacts for insert to authenticated
  with check (app.can(organization_id, app.roles_operate()));
create policy contacts_update on public.contacts for update to authenticated
  using (app.can(organization_id, app.roles_operate()))
  with check (app.can(organization_id, app.roles_operate()));

-- Doadores: só admin e tesoureiro escrevem; auditor lê. Liderança e operador não veem.
alter table public.donors enable row level security;
create policy donors_select on public.donors for select to authenticated
  using (app.can(organization_id, app.roles_sensitive_read()));
create policy donors_insert on public.donors for insert to authenticated
  with check (app.can(organization_id, app.roles_manage()));
create policy donors_update on public.donors for update to authenticated
  using (app.can(organization_id, app.roles_manage()))
  with check (app.can(organization_id, app.roles_manage()));

alter table public.ledger_accounts enable row level security;
create policy ledger_accounts_select on public.ledger_accounts for select to authenticated
  using (app.is_member(organization_id));

-- ---------------------------------------------------------------- criação da organização
create function app.seed_organization(p_org uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_parent uuid;
  r record;
begin
  insert into public.units (organization_id, name, kind) values (p_org, 'Sede', 'sede');

  insert into public.ledger_accounts (organization_id, kind, name, system_code) values
    (p_org, 'patrimonio', 'Saldos iniciais e patrimônio', 'saldos_iniciais'),
    (p_org, 'transitoria', 'Transferências em trânsito', 'transferencias_transito');

  insert into public.payment_methods (organization_id, name)
  select p_org, unnest(array['Pix', 'Dinheiro', 'Cartão de débito', 'Cartão de crédito', 'Boleto', 'Transferência (TED)', 'Cheque', 'Débito automático']);

  -- Plano de categorias padrão de igreja (editável).
  for r in select * from (values
    ('receita', 'Dízimos', null), ('receita', 'Ofertas', null), ('receita', 'Doações', null),
    ('receita', 'Campanhas', null), ('receita', 'Eventos', null), ('receita', 'Rendimentos financeiros', null),
    ('receita', 'Outras receitas', null), ('receita', 'Sobra de caixa', 'sobra_caixa'),
    ('despesa', 'Pessoal e ajudas de custo', null), ('despesa', 'Ocupação e manutenção', null),
    ('despesa', 'Ministérios', null), ('despesa', 'Missões', null), ('despesa', 'Ação social', null),
    ('despesa', 'Eventos', null), ('despesa', 'Materiais e suprimentos', null), ('despesa', 'Construção e obras', null),
    ('despesa', 'Tarifas bancárias', 'tarifas'), ('despesa', 'Impostos e taxas', null),
    ('despesa', 'Outras despesas', null), ('despesa', 'Falta de caixa', 'falta_caixa')
  ) as c(kind, name, system_code)
  loop
    insert into public.categories (organization_id, kind, name, system_code)
    values (p_org, r.kind::public.category_kind, r.name, r.system_code);
  end loop;

  select id into v_parent from public.categories where organization_id = p_org and kind = 'despesa' and name = 'Pessoal e ajudas de custo';
  insert into public.categories (organization_id, kind, parent_id, name)
  select p_org, 'despesa', v_parent, unnest(array['Prebenda pastoral', 'Ajuda de custo', 'Encargos']);

  select id into v_parent from public.categories where organization_id = p_org and kind = 'despesa' and name = 'Ocupação e manutenção';
  insert into public.categories (organization_id, kind, parent_id, name)
  select p_org, 'despesa', v_parent, unnest(array['Aluguel', 'Energia elétrica', 'Água', 'Internet e telefone', 'Manutenção e reparos', 'Limpeza']);

  insert into public.funds (organization_id, name, is_restricted, description) values
    (p_org, 'Construção', true, 'Recursos destinados à obra e construção.'),
    (p_org, 'Missões', true, 'Recursos destinados a missões.'),
    (p_org, 'Ação social', true, 'Recursos destinados à assistência social.'),
    (p_org, 'Manutenção da igreja', true, 'Reserva para manutenção do templo.');
end $$;

create function public.create_organization(p_name text, p_timezone text default 'America/Recife', p_document text default null)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  if auth.uid() is null then
    raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000';
  end if;
  -- Uma pessoa sem vínculo pode criar a igreja e vira administradora. Quem já participa de uma não cria outra por aqui.
  if exists (select 1 from public.memberships where user_id = auth.uid() and is_active) then
    raise exception 'Você já participa de uma organização.' using errcode = '42501';
  end if;
  insert into public.organizations (name, timezone, document, created_by)
  values (trim(p_name), coalesce(p_timezone, 'America/Recife'), nullif(regexp_replace(coalesce(p_document, ''), '\D', '', 'g'), ''), auth.uid())
  returning id into v_org;
  insert into public.memberships (organization_id, user_id, role, created_by)
  values (v_org, auth.uid(), 'admin', auth.uid());
  perform app.seed_organization(v_org);
  return v_org;
end $$;

-- ---------------------------------------------------------------- membros e convites
create function public.invite_member(p_org uuid, p_email text, p_role public.member_role)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_email text := lower(trim(p_email));
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if exists (
    select 1 from public.memberships m join auth.users u on u.id = m.user_id
    where m.organization_id = p_org and lower(u.email) = v_email and m.is_active
  ) then
    raise exception 'Esta pessoa já faz parte da organização.';
  end if;
  update public.invitations set revoked_at = now()
  where organization_id = p_org and email = v_email and accepted_at is null and revoked_at is null;
  insert into public.invitations (organization_id, email, role, invited_by)
  values (p_org, v_email, p_role, auth.uid()) returning id into v_id;
  return v_id;
end $$;

create function public.revoke_invitation(p_invitation uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.invitations where id = p_invitation;
  if v_org is null then raise exception 'Convite não encontrado.'; end if;
  perform app.require(v_org, array['admin']::public.member_role[]);
  update public.invitations set revoked_at = now() where id = p_invitation and accepted_at is null;
end $$;

-- Aceita convites válidos para o e-mail confirmado de quem está logado.
create function public.accept_my_invitations() returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_email text;
  v_count integer := 0;
  r record;
begin
  select lower(email) into v_email from auth.users where id = auth.uid() and email_confirmed_at is not null;
  if v_email is null then return 0; end if;
  for r in
    select * from public.invitations
    where email = v_email and accepted_at is null and revoked_at is null and expires_at > now()
    for update
  loop
    insert into public.memberships (organization_id, user_id, role, created_by)
    values (r.organization_id, auth.uid(), r.role, r.invited_by)
    on conflict (organization_id, user_id) do update set role = excluded.role, is_active = true;
    update public.invitations set accepted_at = now(), accepted_by = auth.uid() where id = r.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

create function public.update_member(p_membership uuid, p_role public.member_role, p_active boolean)
returns void
language plpgsql security definer set search_path = '' as $$
declare m public.memberships;
begin
  select * into m from public.memberships where id = p_membership for update;
  if m.id is null then raise exception 'Vínculo não encontrado.'; end if;
  perform app.require(m.organization_id, array['admin']::public.member_role[]);
  if m.user_id = auth.uid() then
    raise exception 'Você não pode alterar o seu próprio perfil de acesso.' using errcode = '42501';
  end if;
  update public.memberships set role = p_role, is_active = p_active where id = p_membership;
  if not exists (
    select 1 from public.memberships where organization_id = m.organization_id and role = 'admin' and is_active
  ) then
    raise exception 'A organização precisa de pelo menos um administrador ativo.';
  end if;
end $$;

grant execute on all functions in schema app to authenticated;
revoke execute on function public.create_organization(text, text, text) from public, anon;
revoke execute on function public.invite_member(uuid, text, public.member_role) from public, anon;
revoke execute on function public.revoke_invitation(uuid) from public, anon;
revoke execute on function public.accept_my_invitations() from public, anon;
revoke execute on function public.update_member(uuid, public.member_role, boolean) from public, anon;
grant execute on function public.create_organization(text, text, text) to authenticated;
grant execute on function public.invite_member(uuid, text, public.member_role) to authenticated;
grant execute on function public.revoke_invitation(uuid) to authenticated;
grant execute on function public.accept_my_invitations() to authenticated;
grant execute on function public.update_member(uuid, public.member_role, boolean) to authenticated;

-- ====================================================================
-- migrations/20261024000300_razao.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 1 · 003 razão de partidas dobradas
-- Lançamentos, partidas, períodos, estorno, saldo inicial, receitas, despesas, transferências e comprovantes.
-- Convenção: amount_cents > 0 é débito, < 0 é crédito. Toda partida de um lançamento soma zero.

create table public.accounting_periods (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  month date not null check (extract(day from month) = 1),
  status text not null default 'aberto' check (status in ('aberto', 'fechado')),
  closed_at timestamptz,
  closed_by uuid references auth.users (id),
  reopened_at timestamptz,
  reopened_by uuid references auth.users (id),
  reopen_reason text,
  unique (organization_id, month)
);

create table public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  number bigint generated always as identity,
  kind public.entry_kind not null,
  status public.entry_status not null default 'confirmado',
  description text not null check (length(trim(description)) between 2 and 240),
  competence_date date not null,          -- competência
  cash_date date not null,                -- pagamento/recebimento (regime de caixa)
  due_date date,                          -- vencimento, quando houver
  available_date date,                    -- disponibilidade do dinheiro (ex.: liberação do provedor)
  origin public.entry_origin not null default 'manual',
  origin_ref text,                        -- id externo (movimento importado, webhook...) — Fase 2/3
  contact_id uuid,
  donor_id uuid,
  payment_method_id uuid,
  document_ref text,                      -- nº da nota, recibo, comprovante
  cash_session_id uuid,
  transfer_group_id uuid,                 -- agrupa as pernas de uma transferência em trânsito
  counterpart_account_id uuid,            -- conta de destino de uma transferência em trânsito
  reverses_entry_id uuid unique,
  reversal_reason text,
  notes text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  unique (organization_id, id),
  foreign key (organization_id, contact_id) references public.contacts (organization_id, id),
  foreign key (organization_id, donor_id) references public.donors (organization_id, id),
  foreign key (organization_id, payment_method_id) references public.payment_methods (organization_id, id),
  foreign key (organization_id, reverses_entry_id) references public.journal_entries (organization_id, id),
  constraint journal_entries_counterpart_fk foreign key (organization_id, counterpart_account_id) references public.financial_accounts (organization_id, id),
  check ((kind = 'estorno') = (reverses_entry_id is not null)),
  check (available_date is null or available_date >= cash_date)
);
create index journal_entries_cash_idx on public.journal_entries (organization_id, cash_date);
create index journal_entries_competence_idx on public.journal_entries (organization_id, competence_date);
create index journal_entries_transfer_idx on public.journal_entries (transfer_group_id) where transfer_group_id is not null;
create index journal_entries_session_idx on public.journal_entries (cash_session_id) where cash_session_id is not null;
create unique index journal_entries_origin_unique on public.journal_entries (organization_id, origin, origin_ref)
  where origin_ref is not null;

create table public.journal_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  entry_id uuid not null,
  line_no smallint not null,
  ledger_account_id uuid not null,
  amount_cents bigint not null check (amount_cents <> 0),
  unit_id uuid,
  ministry_id uuid,
  cost_center_id uuid,
  project_id uuid,
  fund_id uuid,
  memo text,
  unique (entry_id, line_no),
  foreign key (organization_id, entry_id) references public.journal_entries (organization_id, id),
  foreign key (organization_id, ledger_account_id) references public.ledger_accounts (organization_id, id),
  foreign key (organization_id, unit_id) references public.units (organization_id, id),
  foreign key (organization_id, ministry_id) references public.ministries (organization_id, id),
  foreign key (organization_id, cost_center_id) references public.cost_centers (organization_id, id),
  foreign key (organization_id, project_id) references public.projects (organization_id, id),
  foreign key (organization_id, fund_id) references public.funds (organization_id, id)
);
create index journal_lines_entry_idx on public.journal_lines (entry_id);
create index journal_lines_ledger_idx on public.journal_lines (ledger_account_id);
create index journal_lines_fund_idx on public.journal_lines (fund_id) where fund_id is not null;

-- ---------------------------------------------------------------- invariantes
-- Soma zero e ao menos duas partidas, verificado no fim da transação.
create function app.check_entry_balanced() returns trigger
language plpgsql set search_path = '' as $$
declare v_sum numeric; v_count integer;
begin
  select coalesce(sum(amount_cents), 0), count(*) into v_sum, v_count
  from public.journal_lines where entry_id = new.entry_id;
  if v_count < 2 or v_sum <> 0 then
    raise exception 'Lançamento desequilibrado (partidas: %, soma: %).', v_count, v_sum using errcode = '23514';
  end if;
  return null;
end $$;
create constraint trigger journal_lines_balanced after insert on public.journal_lines
  deferrable initially deferred for each row execute function app.check_entry_balanced();

-- Todo lançamento precisa ter partidas (um cabeçalho vazio é recusado no fim da transação).
create function app.check_entry_has_lines() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from public.journal_lines where entry_id = new.id) then
    raise exception 'Lançamento sem partidas.' using errcode = '23514';
  end if;
  return null;
end $$;
create constraint trigger journal_entries_has_lines after insert on public.journal_entries
  deferrable initially deferred for each row execute function app.check_entry_has_lines();

-- Partidas nunca mudam.
create trigger journal_lines_immutable before update or delete on public.journal_lines
  for each row execute function app.forbid_change();

-- Lançamentos não são apagados; a única mudança permitida é confirmado → estornado.
create function app.guard_entry_update() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Lançamentos não podem ser apagados. Use estorno.' using errcode = '42501';
  end if;
  if old.status = 'confirmado' and new.status = 'estornado'
     and (to_jsonb(new) - 'status') = (to_jsonb(old) - 'status') then
    return new;
  end if;
  raise exception 'Lançamentos confirmados não podem ser alterados. Estorne e lance novamente.' using errcode = '42501';
end $$;
create trigger journal_entries_guard before update or delete on public.journal_entries
  for each row execute function app.guard_entry_update();

create function app.is_period_closed(p_org uuid, p_date date) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.accounting_periods
    where organization_id = p_org and month = date_trunc('month', p_date)::date and status = 'fechado'
  )
$$;

-- Nenhum lançamento entra em mês fechado, seja pela data de caixa ou de competência.
create function app.check_period_open() returns trigger
language plpgsql set search_path = '' as $$
begin
  if app.is_period_closed(new.organization_id, new.cash_date)
     or app.is_period_closed(new.organization_id, new.competence_date) then
    raise exception 'O mês de % está fechado. Reabra o período com justificativa ou use uma data em mês aberto.',
      to_char(least(new.cash_date, new.competence_date), 'MM/YYYY') using errcode = '42501';
  end if;
  return new;
end $$;
create trigger journal_entries_period before insert on public.journal_entries
  for each row execute function app.check_period_open();

create trigger audit_journal_entries after insert or update on public.journal_entries
  for each row execute function app.audit();
create trigger audit_accounting_periods after insert or update on public.accounting_periods
  for each row execute function app.audit();

alter table public.accounting_periods enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
create policy accounting_periods_select on public.accounting_periods for select to authenticated
  using (app.is_member(organization_id));
create policy journal_entries_select on public.journal_entries for select to authenticated
  using (app.is_member(organization_id));
create policy journal_lines_select on public.journal_lines for select to authenticated
  using (app.is_member(organization_id));
-- Sem políticas de escrita: lançamentos só entram pelas funções abaixo.

-- ---------------------------------------------------------------- funções internas
create function app.ledger_of_account(p_org uuid, p_account uuid, p_require_active boolean default true) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid; v_active boolean;
begin
  select l.id, f.is_active into v_id, v_active
  from public.financial_accounts f join public.ledger_accounts l on l.financial_account_id = f.id
  where f.id = p_account and f.organization_id = p_org;
  if v_id is null then raise exception 'Conta financeira não encontrada.'; end if;
  if p_require_active and not v_active then raise exception 'A conta está desativada.'; end if;
  return v_id;
end $$;

create function app.ledger_of_category(p_org uuid, p_category uuid, p_kind public.category_kind) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare v_id uuid; v_kind public.category_kind; v_active boolean;
begin
  select l.id, c.kind, c.is_active into v_id, v_kind, v_active
  from public.categories c join public.ledger_accounts l on l.category_id = c.id
  where c.id = p_category and c.organization_id = p_org;
  if v_id is null then raise exception 'Categoria não encontrada.'; end if;
  if v_kind <> p_kind then raise exception 'A categoria escolhida não é de %.', p_kind; end if;
  if not v_active then raise exception 'A categoria está desativada.'; end if;
  return v_id;
end $$;

create function app.ledger_system(p_org uuid, p_code text) returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.ledger_accounts where organization_id = p_org and system_code = p_code
$$;

create function app.category_system(p_org uuid, p_code text) returns uuid
language sql stable security definer set search_path = '' as $$
  select id from public.categories where organization_id = p_org and system_code = p_code
$$;

-- Insere o cabeçalho e as partidas. p_lines: [{ledger_account_id, amount_cents, fund_id, ministry_id, project_id, cost_center_id, unit_id, memo}]
create function app.insert_entry(p_org uuid, p_header jsonb, p_lines jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_line jsonb;
  v_no smallint := 0;
begin
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) < 2 then
    raise exception 'Lançamento precisa de ao menos duas partidas.';
  end if;
  insert into public.journal_entries (
    organization_id, kind, description, competence_date, cash_date, due_date, available_date, origin, origin_ref,
    contact_id, donor_id, payment_method_id, document_ref, cash_session_id, transfer_group_id, counterpart_account_id,
    reverses_entry_id, reversal_reason, notes, created_by
  ) values (
    p_org, (p_header ->> 'kind')::public.entry_kind, trim(p_header ->> 'description'),
    (p_header ->> 'competence_date')::date, (p_header ->> 'cash_date')::date,
    (p_header ->> 'due_date')::date, (p_header ->> 'available_date')::date,
    coalesce((p_header ->> 'origin')::public.entry_origin, 'manual'), p_header ->> 'origin_ref',
    (p_header ->> 'contact_id')::uuid, (p_header ->> 'donor_id')::uuid, (p_header ->> 'payment_method_id')::uuid,
    nullif(trim(p_header ->> 'document_ref'), ''), (p_header ->> 'cash_session_id')::uuid,
    (p_header ->> 'transfer_group_id')::uuid, (p_header ->> 'counterpart_account_id')::uuid,
    (p_header ->> 'reverses_entry_id')::uuid,
    p_header ->> 'reversal_reason', nullif(trim(p_header ->> 'notes'), ''), auth.uid()
  ) returning id into v_id;

  for v_line in select * from jsonb_array_elements(p_lines) loop
    v_no := v_no + 1;
    insert into public.journal_lines (
      organization_id, entry_id, line_no, ledger_account_id, amount_cents,
      unit_id, ministry_id, cost_center_id, project_id, fund_id, memo
    ) values (
      p_org, v_id, v_no, (v_line ->> 'ledger_account_id')::uuid, (v_line ->> 'amount_cents')::bigint,
      (v_line ->> 'unit_id')::uuid, (v_line ->> 'ministry_id')::uuid, (v_line ->> 'cost_center_id')::uuid,
      (v_line ->> 'project_id')::uuid, (v_line ->> 'fund_id')::uuid, nullif(trim(v_line ->> 'memo'), '')
    );
  end loop;
  return v_id;
end $$;

create function app.check_positive(p_cents bigint, p_label text default 'valor') returns void
language plpgsql immutable as $$
begin
  if p_cents is null or p_cents <= 0 then
    raise exception 'O % precisa ser maior que zero.', p_label using errcode = '22023';
  end if;
end $$;

-- Valida que o caixa físico está aberto e é da conta usada.
create function app.check_cash_session(p_org uuid, p_session uuid, p_account uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_session is null then return; end if;
  if not exists (
    select 1 from public.cash_sessions
    where id = p_session and organization_id = p_org and account_id = p_account and status = 'aberto'
  ) then
    raise exception 'O caixa informado não está aberto para esta conta.';
  end if;
end $$;

-- ---------------------------------------------------------------- caixa físico (tabela usada pelas funções)
create table public.cash_sessions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  account_id uuid not null,
  status text not null default 'aberto' check (status in ('aberto', 'fechado', 'conferido')),
  opened_at timestamptz not null default now(),
  opened_by uuid not null references auth.users (id),
  opening_expected_cents bigint not null,
  opening_counted_cents bigint not null check (opening_counted_cents >= 0),
  opening_reason text,
  closed_at timestamptz,
  closed_by uuid references auth.users (id),
  closing_expected_cents bigint,
  closing_counted_cents bigint check (closing_counted_cents >= 0),
  closing_count_details jsonb,           -- contagem por cédula/moeda, opcional
  difference_cents bigint,
  difference_reason text,
  adjustment_entry_id uuid,
  verified_at timestamptz,
  verified_by uuid references auth.users (id),
  verification_notes text,
  unique (organization_id, id),
  foreign key (organization_id, account_id) references public.financial_accounts (organization_id, id),
  foreign key (organization_id, adjustment_entry_id) references public.journal_entries (organization_id, id),
  check (verified_by is null or verified_by <> closed_by)
);
create unique index cash_sessions_one_open on public.cash_sessions (account_id) where status = 'aberto';

alter table public.journal_entries
  add constraint journal_entries_cash_session_fk foreign key (organization_id, cash_session_id)
  references public.cash_sessions (organization_id, id);

alter table public.cash_sessions enable row level security;
create policy cash_sessions_select on public.cash_sessions for select to authenticated
  using (app.is_member(organization_id));
create trigger audit_cash_sessions after insert or update on public.cash_sessions
  for each row execute function app.audit();

-- ---------------------------------------------------------------- saldo inicial
-- Lança (ou substitui, por estorno) o saldo inicial de uma conta contra "Saldos iniciais".
create function public.set_opening_balance(p_account uuid, p_amount_cents bigint, p_date date)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid;
  v_ledger uuid;
  v_prev uuid;
  v_id uuid;
begin
  select organization_id into v_org from public.financial_accounts where id = p_account;
  if v_org is null then raise exception 'Conta financeira não encontrada.'; end if;
  perform app.require(v_org, app.roles_manage());
  if p_amount_cents is null or p_amount_cents < 0 then
    raise exception 'Saldo inicial não pode ser negativo. Para conta devedora, registre um ajuste.';
  end if;
  v_ledger := app.ledger_of_account(v_org, p_account, false);

  -- Saldo inicial anterior ainda válido é estornado (histórico preservado).
  select e.id into v_prev from public.journal_entries e
  join public.journal_lines l on l.entry_id = e.id and l.ledger_account_id = v_ledger
  where e.organization_id = v_org and e.kind = 'saldo_inicial' and e.status = 'confirmado'
  limit 1;
  if v_prev is not null then
    perform public.reverse_entry(v_prev, 'Saldo inicial substituído',
      (select cash_date from public.journal_entries where id = v_prev));
  end if;

  perform set_config('app.opening_date_change', 'on', true);
  update public.financial_accounts set opening_date = p_date where id = p_account and opening_date <> p_date;
  perform set_config('app.opening_date_change', '', true);
  if p_amount_cents = 0 then return null; end if;

  v_id := app.insert_entry(v_org,
    jsonb_build_object('kind', 'saldo_inicial', 'description', 'Saldo inicial',
      'competence_date', p_date, 'cash_date', p_date, 'origin', 'sistema'),
    jsonb_build_array(
      jsonb_build_object('ledger_account_id', v_ledger, 'amount_cents', p_amount_cents),
      jsonb_build_object('ledger_account_id', app.ledger_system(v_org, 'saldos_iniciais'), 'amount_cents', -p_amount_cents)
    ));
  return v_id;
end $$;

-- A data de abertura só muda por set_opening_balance.
create or replace function app.check_financial_account_update() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.kind <> old.kind then
    raise exception 'O tipo da conta não pode ser alterado depois de criada.';
  end if;
  if new.opening_date <> old.opening_date and coalesce(current_setting('app.opening_date_change', true), '') <> 'on' then
    raise exception 'Use "Ajustar saldo inicial" para mudar a data de abertura.';
  end if;
  return new;
end $$;

-- Cria a conta e já lança o saldo inicial, numa única transação.
create function public.create_financial_account(
  p_org uuid, p_name text, p_kind public.account_kind, p_provider public.account_provider,
  p_opening_date date, p_opening_cents bigint default 0,
  p_institution text default null, p_account_hint text default null, p_color text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform app.require(p_org, app.roles_manage());
  insert into public.financial_accounts (organization_id, name, kind, provider, opening_date, institution, account_hint, color, created_by)
  values (p_org, trim(p_name), p_kind, coalesce(p_provider, 'manual'), p_opening_date,
          nullif(trim(p_institution), ''), nullif(trim(p_account_hint), ''), p_color, auth.uid())
  returning id into v_id;
  if coalesce(p_opening_cents, 0) > 0 then
    perform public.set_opening_balance(v_id, p_opening_cents, p_opening_date);
  end if;
  return v_id;
end $$;

-- Saldo inicial de um fundo: reclassifica parte do patrimônio inicial como recurso vinculado.
create function public.set_fund_opening_balance(p_fund uuid, p_amount_cents bigint, p_date date)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_equity uuid;
begin
  select organization_id into v_org from public.funds where id = p_fund;
  if v_org is null then raise exception 'Fundo não encontrado.'; end if;
  perform app.require(v_org, app.roles_manage());
  perform app.check_positive(p_amount_cents);
  v_equity := app.ledger_system(v_org, 'saldos_iniciais');
  return app.insert_entry(v_org,
    jsonb_build_object('kind', 'reclassificacao', 'description', 'Saldo inicial do fundo',
      'competence_date', p_date, 'cash_date', p_date, 'origin', 'sistema'),
    jsonb_build_array(
      jsonb_build_object('ledger_account_id', v_equity, 'amount_cents', p_amount_cents),
      jsonb_build_object('ledger_account_id', v_equity, 'amount_cents', -p_amount_cents, 'fund_id', p_fund)
    ));
end $$;

-- ---------------------------------------------------------------- receitas
-- Recebimento: débito na conta pelo líquido, débito em tarifa (se houver) e crédito na receita pelo bruto.
create function public.post_income(
  p_org uuid,
  p_account_id uuid,
  p_category_id uuid,
  p_gross_cents bigint,
  p_cash_date date,
  p_description text,
  p_competence_date date default null,
  p_fee_cents bigint default 0,
  p_fund_id uuid default null,
  p_ministry_id uuid default null,
  p_project_id uuid default null,
  p_cost_center_id uuid default null,
  p_donor_id uuid default null,
  p_payment_method_id uuid default null,
  p_document_ref text default null,
  p_cash_session_id uuid default null,
  p_available_date date default null,
  p_notes text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_dims jsonb;
  v_lines jsonb;
  v_fee bigint := coalesce(p_fee_cents, 0);
begin
  perform app.require(p_org, app.roles_operate());
  perform app.check_positive(p_gross_cents);
  if v_fee < 0 or v_fee >= p_gross_cents then
    raise exception 'A tarifa precisa ser menor que o valor bruto.';
  end if;
  if p_donor_id is not null and not app.has_role(p_org, app.roles_manage()) then
    raise exception 'Somente administrador ou tesoureiro vinculam doadores identificados.' using errcode = '42501';
  end if;
  perform app.check_cash_session(p_org, p_cash_session_id, p_account_id);

  v_dims := jsonb_strip_nulls(jsonb_build_object('fund_id', p_fund_id, 'ministry_id', p_ministry_id,
    'project_id', p_project_id, 'cost_center_id', p_cost_center_id));
  v_lines := jsonb_build_array(
    jsonb_build_object('ledger_account_id', app.ledger_of_account(p_org, p_account_id), 'amount_cents', p_gross_cents - v_fee),
    jsonb_build_object('ledger_account_id', app.ledger_of_category(p_org, p_category_id, 'receita'), 'amount_cents', -p_gross_cents) || v_dims
  );
  if v_fee > 0 then
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'ledger_account_id', app.ledger_of_category(p_org, app.category_system(p_org, 'tarifas'), 'despesa'),
      'amount_cents', v_fee, 'memo', 'Tarifa do recebimento') || (v_dims - 'fund_id'));
  end if;

  return app.insert_entry(p_org, jsonb_build_object(
    'kind', 'receita', 'description', p_description,
    'competence_date', coalesce(p_competence_date, p_cash_date), 'cash_date', p_cash_date,
    'available_date', p_available_date,
    'origin', case when p_cash_session_id is null then 'manual' else 'caixa' end,
    'donor_id', p_donor_id, 'payment_method_id', p_payment_method_id, 'document_ref', p_document_ref,
    'cash_session_id', p_cash_session_id, 'notes', p_notes), v_lines);
end $$;

-- ---------------------------------------------------------------- despesas (com rateio)
-- p_splits: [{category_id, amount_cents, fund_id?, ministry_id?, project_id?, cost_center_id?, memo?}]
create function public.post_expense(
  p_org uuid,
  p_account_id uuid,
  p_splits jsonb,
  p_cash_date date,
  p_description text,
  p_competence_date date default null,
  p_due_date date default null,
  p_contact_id uuid default null,
  p_payment_method_id uuid default null,
  p_document_ref text default null,
  p_cash_session_id uuid default null,
  p_notes text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_total bigint := 0;
  v_lines jsonb := '[]'::jsonb;
  s jsonb;
  v_amount bigint;
begin
  perform app.require(p_org, app.roles_operate());
  if jsonb_typeof(p_splits) <> 'array' or jsonb_array_length(p_splits) = 0 then
    raise exception 'Informe ao menos uma categoria.';
  end if;
  perform app.check_cash_session(p_org, p_cash_session_id, p_account_id);

  for s in select * from jsonb_array_elements(p_splits) loop
    v_amount := (s ->> 'amount_cents')::bigint;
    perform app.check_positive(v_amount, 'valor de cada rateio');
    v_total := v_total + v_amount;
    v_lines := v_lines || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
      'ledger_account_id', app.ledger_of_category(p_org, (s ->> 'category_id')::uuid, 'despesa'),
      'amount_cents', v_amount,
      'fund_id', s ->> 'fund_id', 'ministry_id', s ->> 'ministry_id',
      'project_id', s ->> 'project_id', 'cost_center_id', s ->> 'cost_center_id', 'memo', s ->> 'memo')));
  end loop;

  v_lines := jsonb_build_array(jsonb_build_object(
    'ledger_account_id', app.ledger_of_account(p_org, p_account_id), 'amount_cents', -v_total)) || v_lines;

  return app.insert_entry(p_org, jsonb_build_object(
    'kind', 'despesa', 'description', p_description,
    'competence_date', coalesce(p_competence_date, p_cash_date), 'cash_date', p_cash_date, 'due_date', p_due_date,
    'origin', case when p_cash_session_id is null then 'manual' else 'caixa' end,
    'contact_id', p_contact_id, 'payment_method_id', p_payment_method_id, 'document_ref', p_document_ref,
    'cash_session_id', p_cash_session_id, 'notes', p_notes), v_lines);
end $$;

-- ---------------------------------------------------------------- transferências
-- Entre contas da igreja: só movimenta ativo, nunca receita ou despesa.
-- Sem data de chegada (ou mesma data): um lançamento. Com data posterior: fica em trânsito até confirmar.
create function public.post_transfer(
  p_org uuid,
  p_from_account uuid,
  p_to_account uuid,
  p_amount_cents bigint,
  p_sent_date date,
  p_description text default null,
  p_in_transit boolean default false,
  p_fee_cents bigint default 0,
  p_cash_session_id uuid default null,
  p_document_ref text default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_from uuid;
  v_to uuid;
  v_fee bigint := coalesce(p_fee_cents, 0);
  v_lines jsonb;
  v_group uuid := gen_random_uuid();
  v_desc text;
begin
  perform app.require(p_org, app.roles_operate());
  perform app.check_positive(p_amount_cents);
  if v_fee < 0 then raise exception 'Tarifa inválida.'; end if;
  if p_from_account = p_to_account then raise exception 'Escolha contas diferentes.'; end if;
  perform app.check_cash_session(p_org, p_cash_session_id, p_from_account);
  v_from := app.ledger_of_account(p_org, p_from_account);
  v_to := app.ledger_of_account(p_org, p_to_account);
  v_desc := coalesce(nullif(trim(p_description), ''), 'Transferência entre contas');

  v_lines := jsonb_build_array(
    jsonb_build_object('ledger_account_id', v_from, 'amount_cents', -(p_amount_cents + v_fee)),
    jsonb_build_object('ledger_account_id',
      case when p_in_transit then app.ledger_system(p_org, 'transferencias_transito') else v_to end,
      'amount_cents', p_amount_cents)
  );
  if v_fee > 0 then
    v_lines := v_lines || jsonb_build_array(jsonb_build_object(
      'ledger_account_id', app.ledger_of_category(p_org, app.category_system(p_org, 'tarifas'), 'despesa'),
      'amount_cents', v_fee, 'memo', 'Tarifa da transferência'));
  end if;

  return app.insert_entry(p_org, jsonb_build_object(
    'kind', 'transferencia', 'description', v_desc,
    'competence_date', p_sent_date, 'cash_date', p_sent_date,
    'origin', case when p_cash_session_id is null then 'manual' else 'caixa' end,
    'cash_session_id', p_cash_session_id, 'document_ref', p_document_ref,
    'transfer_group_id', case when p_in_transit then v_group end,
    'counterpart_account_id', case when p_in_transit then p_to_account end), v_lines);
end $$;

-- Confirma a chegada de uma transferência em trânsito.
create function public.confirm_transfer_arrival(p_entry_id uuid, p_received_date date)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  e public.journal_entries;
  v_transit uuid;
  v_amount bigint;
  v_to uuid;
begin
  select * into e from public.journal_entries where id = p_entry_id;
  if e.id is null or e.transfer_group_id is null then raise exception 'Transferência em trânsito não encontrada.'; end if;
  perform app.require(e.organization_id, app.roles_operate());
  if e.status <> 'confirmado' then raise exception 'Esta transferência foi estornada.'; end if;
  if e.counterpart_account_id is null then raise exception 'Este lançamento não é o envio de uma transferência em trânsito.'; end if;
  if exists (select 1 from public.journal_entries where transfer_group_id = e.transfer_group_id and id <> e.id and kind = 'transferencia' and status = 'confirmado') then
    raise exception 'A chegada desta transferência já foi confirmada.';
  end if;
  if p_received_date < e.cash_date then raise exception 'A chegada não pode ser antes do envio.'; end if;
  v_transit := app.ledger_system(e.organization_id, 'transferencias_transito');
  select amount_cents into v_amount from public.journal_lines where entry_id = e.id and ledger_account_id = v_transit;
  v_to := app.ledger_of_account(e.organization_id, e.counterpart_account_id);

  return app.insert_entry(e.organization_id, jsonb_build_object(
    'kind', 'transferencia', 'description', e.description || ' (chegada)',
    'competence_date', p_received_date, 'cash_date', p_received_date, 'origin', 'manual',
    'transfer_group_id', e.transfer_group_id),
    jsonb_build_array(
      jsonb_build_object('ledger_account_id', v_to, 'amount_cents', v_amount),
      jsonb_build_object('ledger_account_id', v_transit, 'amount_cents', -v_amount)));
end $$;

-- ---------------------------------------------------------------- estorno
create function public.reverse_entry(p_entry_id uuid, p_reason text, p_date date default null)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  e public.journal_entries;
  v_date date;
  v_lines jsonb;
  v_id uuid;
begin
  select * into e from public.journal_entries where id = p_entry_id for update;
  if e.id is null then raise exception 'Lançamento não encontrado.'; end if;
  perform app.require(e.organization_id, app.roles_manage());
  if e.status = 'estornado' then raise exception 'Este lançamento já foi estornado.'; end if;
  if e.kind = 'estorno' then raise exception 'Um estorno não pode ser estornado. Faça um novo lançamento.'; end if;
  if length(trim(coalesce(p_reason, ''))) < 5 then raise exception 'Explique o motivo do estorno (mínimo 5 caracteres).'; end if;
  -- Transferência em trânsito já recebida: estorne primeiro a chegada.
  if e.transfer_group_id is not null and exists (
    select 1 from public.journal_entries x
    where x.transfer_group_id = e.transfer_group_id and x.id <> e.id and x.kind = 'transferencia'
      and x.status = 'confirmado' and x.created_at > e.created_at
  ) then
    raise exception 'Estorne primeiro a confirmação de chegada desta transferência.';
  end if;

  v_date := coalesce(p_date, app.org_today(e.organization_id));
  if v_date < e.cash_date then raise exception 'O estorno não pode ter data anterior ao lançamento.'; end if;

  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
    'ledger_account_id', l.ledger_account_id, 'amount_cents', -l.amount_cents,
    'unit_id', l.unit_id, 'ministry_id', l.ministry_id, 'cost_center_id', l.cost_center_id,
    'project_id', l.project_id, 'fund_id', l.fund_id, 'memo', l.memo)) order by l.line_no)
  into v_lines from public.journal_lines l where l.entry_id = e.id;

  perform set_config('app.audit_reason', trim(p_reason), true);
  update public.journal_entries set status = 'estornado' where id = e.id;
  v_id := app.insert_entry(e.organization_id, jsonb_build_object(
    'kind', 'estorno', 'description', 'Estorno: ' || left(e.description, 200),
    'competence_date', v_date, 'cash_date', v_date, 'origin', 'manual',
    'reverses_entry_id', e.id, 'reversal_reason', trim(p_reason),
    'cash_session_id', case when exists (select 1 from public.cash_sessions s where s.id = e.cash_session_id and s.status = 'aberto') then e.cash_session_id end,
    'transfer_group_id', e.transfer_group_id), v_lines);
  return v_id;
end $$;

-- ---------------------------------------------------------------- períodos
create function public.close_period(p_org uuid, p_month date) returns void
language plpgsql security definer set search_path = '' as $$
declare v_month date := date_trunc('month', p_month)::date;
begin
  perform app.require(p_org, app.roles_manage());
  if v_month >= date_trunc('month', app.org_today(p_org))::date then
    raise exception 'Só é possível fechar meses que já terminaram.';
  end if;
  if exists (select 1 from public.cash_sessions s where s.organization_id = p_org and s.status = 'aberto'
             and s.opened_at < (v_month + interval '1 month')) then
    raise exception 'Feche os caixas abertos antes de fechar o mês.';
  end if;
  insert into public.accounting_periods (organization_id, month, status, closed_at, closed_by)
  values (p_org, v_month, 'fechado', now(), auth.uid())
  on conflict (organization_id, month) do update set status = 'fechado', closed_at = now(), closed_by = auth.uid();
end $$;

create function public.reopen_period(p_org uuid, p_month date, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, app.roles_manage());
  if length(trim(coalesce(p_reason, ''))) < 10 then
    raise exception 'Explique o motivo da reabertura (mínimo 10 caracteres).';
  end if;
  perform set_config('app.audit_reason', trim(p_reason), true);
  update public.accounting_periods
  set status = 'aberto', reopened_at = now(), reopened_by = auth.uid(), reopen_reason = trim(p_reason)
  where organization_id = p_org and month = date_trunc('month', p_month)::date and status = 'fechado';
  if not found then raise exception 'Este mês não está fechado.'; end if;
end $$;

-- ---------------------------------------------------------------- comprovantes
create table public.attachments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  entry_id uuid not null,
  storage_path text not null unique,
  file_name text not null,
  mime_type text not null check (mime_type in ('application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic')),
  size_bytes integer not null check (size_bytes > 0 and size_bytes <= 10485760),
  sha256 text,
  uploaded_by uuid not null default auth.uid() references auth.users (id),
  uploaded_at timestamptz not null default now(),
  foreign key (organization_id, entry_id) references public.journal_entries (organization_id, id),
  check (storage_path like organization_id::text || '/%')
);
create index attachments_entry_idx on public.attachments (entry_id);
alter table public.attachments enable row level security;
create policy attachments_select on public.attachments for select to authenticated
  using (app.is_member(organization_id));
create policy attachments_insert on public.attachments for insert to authenticated
  with check (app.can(organization_id, app.roles_operate()) and uploaded_by = auth.uid());
create trigger attachments_immutable before update or delete on public.attachments
  for each row execute function app.forbid_change();
create trigger audit_attachments after insert on public.attachments
  for each row execute function app.audit();

-- ---------------------------------------------------------------- permissões de execução
grant execute on all functions in schema app to authenticated;
do $$
declare f text;
begin
  foreach f in array array[
    'set_opening_balance(uuid, bigint, date)',
    'create_financial_account(uuid, text, public.account_kind, public.account_provider, date, bigint, text, text, text)',
    'set_fund_opening_balance(uuid, bigint, date)',
    'post_income(uuid, uuid, uuid, bigint, date, text, date, bigint, uuid, uuid, uuid, uuid, uuid, uuid, text, uuid, date, text)',
    'post_expense(uuid, uuid, jsonb, date, text, date, date, uuid, uuid, text, uuid, text)',
    'post_transfer(uuid, uuid, uuid, bigint, date, text, boolean, bigint, uuid, text)',
    'confirm_transfer_arrival(uuid, date)',
    'reverse_entry(uuid, text, date)',
    'close_period(uuid, date)',
    'reopen_period(uuid, date, text)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ====================================================================
-- migrations/20261024000400_caixa_relatorios.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 1 · 004 caixa físico, saldos, relatórios e armazenamento
-- Fórmulas dos indicadores estão documentadas em docs/INDICADORES.md.

-- ---------------------------------------------------------------- saldo calculado
create function app.ledger_balance(p_ledger uuid, p_as_of date default null) returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(l.amount_cents), 0)::bigint
  from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
  where l.ledger_account_id = p_ledger and (p_as_of is null or e.cash_date <= p_as_of)
$$;

-- ---------------------------------------------------------------- caixa físico
create function app.post_cash_difference(p_session public.cash_sessions, p_diff bigint, p_reason text, p_label text)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_session.organization_id;
  v_asset uuid := app.ledger_of_account(v_org, p_session.account_id);
  v_today date := app.org_today(v_org);
  v_result uuid;
begin
  if p_diff = 0 then return null; end if;
  if length(trim(coalesce(p_reason, ''))) < 5 then
    raise exception 'Houve diferença de % na contagem. Explique o motivo (mínimo 5 caracteres).',
      replace(to_char(abs(p_diff) / 100.0, 'FM999999990.00'), '.', ',');
  end if;
  v_result := case when p_diff > 0
    then app.ledger_of_category(v_org, app.category_system(v_org, 'sobra_caixa'), 'receita')
    else app.ledger_of_category(v_org, app.category_system(v_org, 'falta_caixa'), 'despesa') end;
  return app.insert_entry(v_org, jsonb_build_object(
      'kind', 'ajuste', 'description', p_label || ': ' || left(trim(p_reason), 180),
      'competence_date', v_today, 'cash_date', v_today, 'origin', 'caixa', 'cash_session_id', p_session.id),
    jsonb_build_array(
      jsonb_build_object('ledger_account_id', v_asset, 'amount_cents', p_diff),
      jsonb_build_object('ledger_account_id', v_result, 'amount_cents', -p_diff)));
end $$;

create function public.open_cash_session(p_account uuid, p_counted_cents bigint, p_reason text default null)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid;
  v_kind public.account_kind;
  v_expected bigint;
  s public.cash_sessions;
begin
  select organization_id, kind into v_org, v_kind from public.financial_accounts where id = p_account and is_active;
  if v_org is null then raise exception 'Conta não encontrada ou desativada.'; end if;
  perform app.require(v_org, app.roles_operate());
  if v_kind <> 'caixa_fisico' then raise exception 'Somente contas do tipo caixa físico têm abertura e fechamento.'; end if;
  if p_counted_cents is null or p_counted_cents < 0 then raise exception 'Informe o valor contado.'; end if;
  if exists (select 1 from public.cash_sessions where account_id = p_account and status = 'aberto') then
    raise exception 'Este caixa já está aberto.';
  end if;
  v_expected := app.ledger_balance(app.ledger_of_account(v_org, p_account));

  insert into public.cash_sessions (organization_id, account_id, opened_by, opening_expected_cents, opening_counted_cents, opening_reason)
  values (v_org, p_account, auth.uid(), v_expected, p_counted_cents, nullif(trim(p_reason), ''))
  returning * into s;
  perform app.post_cash_difference(s, p_counted_cents - v_expected, p_reason, 'Diferença na abertura do caixa');
  return s.id;
end $$;

create function public.close_cash_session(p_session uuid, p_counted_cents bigint, p_count_details jsonb default null, p_reason text default null)
returns bigint
language plpgsql security definer set search_path = '' as $$
declare
  s public.cash_sessions;
  v_expected bigint;
  v_diff bigint;
  v_adj uuid;
begin
  select * into s from public.cash_sessions where id = p_session for update;
  if s.id is null then raise exception 'Caixa não encontrado.'; end if;
  perform app.require(s.organization_id, app.roles_operate());
  if s.status <> 'aberto' then raise exception 'Este caixa já foi fechado.'; end if;
  if p_counted_cents is null or p_counted_cents < 0 then raise exception 'Informe o valor contado.'; end if;

  v_expected := app.ledger_balance(app.ledger_of_account(s.organization_id, s.account_id, false));
  v_diff := p_counted_cents - v_expected;
  v_adj := app.post_cash_difference(s, v_diff, p_reason, 'Diferença no fechamento do caixa');

  update public.cash_sessions set
    status = 'fechado', closed_at = now(), closed_by = auth.uid(),
    closing_expected_cents = v_expected, closing_counted_cents = p_counted_cents,
    closing_count_details = p_count_details, difference_cents = v_diff,
    difference_reason = nullif(trim(p_reason), ''), adjustment_entry_id = v_adj
  where id = s.id;
  return v_diff;
end $$;

-- Conferência por outra pessoa (segregação de funções).
create function public.verify_cash_session(p_session uuid, p_notes text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.cash_sessions;
begin
  select * into s from public.cash_sessions where id = p_session for update;
  if s.id is null then raise exception 'Caixa não encontrado.'; end if;
  perform app.require(s.organization_id, array['admin', 'tesoureiro', 'aprovador']::public.member_role[]);
  if s.status <> 'fechado' then raise exception 'Só é possível conferir um caixa fechado e ainda não conferido.'; end if;
  if s.closed_by = auth.uid() or s.opened_by = auth.uid() then
    raise exception 'A conferência precisa ser feita por outra pessoa, não por quem abriu ou fechou o caixa.' using errcode = '42501';
  end if;
  update public.cash_sessions set status = 'conferido', verified_at = now(), verified_by = auth.uid(),
    verification_notes = nullif(trim(p_notes), '')
  where id = s.id;
end $$;

-- ---------------------------------------------------------------- relatórios
-- Todas as funções de relatório são SECURITY INVOKER: o RLS das tabelas vale para quem consulta.

create function public.account_balances(p_org uuid, p_as_of date default null)
returns table (
  account_id uuid, name text, kind public.account_kind, provider public.account_provider,
  is_active boolean, color text, balance_cents bigint, last_movement date, balance_source text
)
language sql stable set search_path = '' as $$
  select f.id, f.name, f.kind, f.provider, f.is_active, f.color,
    coalesce(sum(l.amount_cents) filter (where p_as_of is null or e.cash_date <= p_as_of), 0)::bigint,
    max(e.cash_date) filter (where p_as_of is null or e.cash_date <= p_as_of),
    'calculado'::text
  from public.financial_accounts f
  join public.ledger_accounts la on la.financial_account_id = f.id
  left join public.journal_lines l on l.ledger_account_id = la.id
  left join public.journal_entries e on e.id = l.entry_id
  where f.organization_id = p_org
  group by f.id
  order by f.is_active desc, f.kind, f.name
$$;

-- Saldo de cada fundo = créditos − débitos das partidas de resultado e patrimônio marcadas com o fundo.
create function public.fund_balances(p_org uuid, p_as_of date default null)
returns table (fund_id uuid, name text, is_restricted boolean, balance_cents bigint)
language sql stable set search_path = '' as $$
  select f.id, f.name, f.is_restricted,
    coalesce(-sum(l.amount_cents) filter (where p_as_of is null or e.cash_date <= p_as_of), 0)::bigint
  from public.funds f
  left join public.journal_lines l on l.fund_id = f.id
  left join public.journal_entries e on e.id = l.entry_id
  where f.organization_id = p_org
  group by f.id
  order by f.is_restricted desc, f.name
$$;

-- Total, vinculado, livre e em trânsito numa data.
create function public.balance_summary(p_org uuid, p_as_of date default null)
returns table (total_cents bigint, restricted_cents bigint, free_cents bigint, in_transit_cents bigint, as_of date)
language sql stable set search_path = '' as $$
  with accounts as (
    select coalesce(sum(balance_cents), 0)::bigint as total from public.account_balances(p_org, p_as_of)
  ), restricted as (
    select coalesce(sum(greatest(balance_cents, 0)), 0)::bigint as total
    from public.fund_balances(p_org, p_as_of) where is_restricted
  ), transit as (
    select coalesce(sum(l.amount_cents), 0)::bigint as total
    from public.journal_lines l
    join public.ledger_accounts la on la.id = l.ledger_account_id and la.system_code = 'transferencias_transito'
    join public.journal_entries e on e.id = l.entry_id
    where l.organization_id = p_org and (p_as_of is null or e.cash_date <= p_as_of)
  )
  select a.total + t.total, r.total, a.total + t.total - r.total, t.total,
         coalesce(p_as_of, (select app.org_today(p_org)))
  from accounts a, restricted r, transit t
$$;

-- Partidas de receita e despesa no período, com os filtros do dashboard.
-- valor positivo = receita recebida / despesa paga; estornos entram com sinal invertido.
create function app.result_lines(
  p_org uuid, p_start date, p_end date, p_basis text default 'caixa',
  p_account uuid default null, p_fund uuid default null, p_ministry uuid default null,
  p_project uuid default null, p_category uuid default null, p_unit uuid default null
) returns table (
  entry_id uuid, ref_date date, kind public.ledger_kind, category_id uuid, value_cents bigint,
  fund_id uuid, ministry_id uuid, project_id uuid
)
language sql stable set search_path = '' as $$
  with recursive cats as (
    select c.id from public.categories c where c.id = p_category
    union all
    select c.id from public.categories c join cats on c.parent_id = cats.id
  )
  select e.id,
    case when p_basis = 'competencia' then e.competence_date else e.cash_date end,
    la.kind, la.category_id,
    (case when la.kind = 'receita' then -l.amount_cents else l.amount_cents end)::bigint,
    l.fund_id, l.ministry_id, l.project_id
  from public.journal_lines l
  join public.journal_entries e on e.id = l.entry_id
  join public.ledger_accounts la on la.id = l.ledger_account_id
  where l.organization_id = p_org
    and la.kind in ('receita', 'despesa')
    and (case when p_basis = 'competencia' then e.competence_date else e.cash_date end) between p_start and p_end
    and (p_fund is null or l.fund_id = p_fund)
    and (p_ministry is null or l.ministry_id = p_ministry)
    and (p_project is null or l.project_id = p_project)
    and (p_unit is null or l.unit_id = p_unit)
    and (p_category is null or la.category_id in (select id from cats))
    and (p_account is null or exists (
      select 1 from public.journal_lines a join public.ledger_accounts fa on fa.id = a.ledger_account_id
      where a.entry_id = e.id and fa.financial_account_id = p_account))
$$;

create function public.report_totals(
  p_org uuid, p_start date, p_end date, p_basis text default 'caixa',
  p_account uuid default null, p_fund uuid default null, p_ministry uuid default null,
  p_project uuid default null, p_category uuid default null, p_unit uuid default null
) returns table (income_cents bigint, expense_cents bigint, result_cents bigint, entries_count bigint)
language sql stable set search_path = '' as $$
  select
    coalesce(sum(value_cents) filter (where kind = 'receita'), 0)::bigint,
    coalesce(sum(value_cents) filter (where kind = 'despesa'), 0)::bigint,
    (coalesce(sum(value_cents) filter (where kind = 'receita'), 0) - coalesce(sum(value_cents) filter (where kind = 'despesa'), 0))::bigint,
    count(distinct entry_id)
  from app.result_lines(p_org, p_start, p_end, p_basis, p_account, p_fund, p_ministry, p_project, p_category, p_unit)
$$;

create function public.report_monthly(
  p_org uuid, p_start date, p_end date, p_basis text default 'caixa',
  p_account uuid default null, p_fund uuid default null, p_ministry uuid default null,
  p_project uuid default null, p_category uuid default null, p_unit uuid default null
) returns table (month date, income_cents bigint, expense_cents bigint, result_cents bigint)
language sql stable set search_path = '' as $$
  with months as (
    select generate_series(date_trunc('month', p_start), date_trunc('month', p_end), interval '1 month')::date as month
  ), totals as (
    select date_trunc('month', ref_date)::date as month,
      sum(value_cents) filter (where kind = 'receita') as income,
      sum(value_cents) filter (where kind = 'despesa') as expense
    from app.result_lines(p_org, p_start, p_end, p_basis, p_account, p_fund, p_ministry, p_project, p_category, p_unit)
    group by 1
  )
  select m.month, coalesce(t.income, 0)::bigint, coalesce(t.expense, 0)::bigint,
    (coalesce(t.income, 0) - coalesce(t.expense, 0))::bigint
  from months m left join totals t using (month)
  order by m.month
$$;

-- Totais por categoria, agrupando subcategorias na categoria principal quando p_rollup.
create function public.report_by_category(
  p_org uuid, p_start date, p_end date, p_kind public.category_kind, p_basis text default 'caixa',
  p_account uuid default null, p_fund uuid default null, p_ministry uuid default null,
  p_project uuid default null, p_unit uuid default null, p_rollup boolean default true
) returns table (category_id uuid, category_name text, parent_name text, total_cents bigint)
language sql stable set search_path = '' as $$
  select
    case when p_rollup then coalesce(c.parent_id, c.id) else c.id end,
    case when p_rollup then coalesce(p.name, c.name) else c.name end,
    case when p_rollup then null else p.name end,
    sum(r.value_cents)::bigint
  from app.result_lines(p_org, p_start, p_end, p_basis, p_account, p_fund, p_ministry, p_project, null, p_unit) r
  join public.categories c on c.id = r.category_id
  left join public.categories p on p.id = c.parent_id
  where r.kind = p_kind::text::public.ledger_kind
  group by 1, 2, 3
  having sum(r.value_cents) <> 0
  order by 4 desc
$$;

-- Extrato de uma conta com saldo acumulado.
create function public.account_statement(p_account uuid, p_start date, p_end date)
returns table (
  entry_id uuid, number bigint, cash_date date, kind public.entry_kind, status public.entry_status,
  description text, amount_cents bigint, balance_cents bigint
)
language sql stable set search_path = '' as $$
  with la as (
    select id from public.ledger_accounts where financial_account_id = p_account
  ), moves as (
    select e.id, e.number, e.cash_date, e.kind, e.status, e.description, e.created_at, l.amount_cents
    from public.journal_lines l join public.journal_entries e on e.id = l.entry_id
    where l.ledger_account_id = (select id from la)
  ), opening as (
    select coalesce(sum(amount_cents), 0) as v from moves where cash_date < p_start
  )
  select m.id, m.number, m.cash_date, m.kind, m.status, m.description, m.amount_cents,
    ((select v from opening) + sum(m.amount_cents) over (order by m.cash_date, m.number rows between unbounded preceding and current row))::bigint
  from moves m
  where m.cash_date between p_start and p_end
  order by m.cash_date, m.number
$$;

grant execute on all functions in schema app to authenticated;
do $$
declare f text;
begin
  foreach f in array array[
    'open_cash_session(uuid, bigint, text)',
    'close_cash_session(uuid, bigint, jsonb, text)',
    'verify_cash_session(uuid, text)',
    'account_balances(uuid, date)',
    'fund_balances(uuid, date)',
    'balance_summary(uuid, date)',
    'report_totals(uuid, date, date, text, uuid, uuid, uuid, uuid, uuid, uuid)',
    'report_monthly(uuid, date, date, text, uuid, uuid, uuid, uuid, uuid, uuid)',
    'report_by_category(uuid, date, date, public.category_kind, text, uuid, uuid, uuid, uuid, uuid, boolean)',
    'account_statement(uuid, date, date)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ---------------------------------------------------------------- armazenamento privado
create function app.try_uuid(p text) returns uuid
language plpgsql immutable as $$
begin
  return p::uuid;
exception when others then
  return null;
end $$;
grant execute on function app.try_uuid(text) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('comprovantes', 'comprovantes', false, 10485760,
        array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic'])
on conflict (id) do update set public = false;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('identidade', 'identidade', false, 2097152, array['image/png', 'image/jpeg', 'image/svg+xml', 'image/webp'])
on conflict (id) do update set public = false;

-- Caminho: {organization_id}/{entry_id}/{arquivo}. Leitura só por membros; envio por quem lança. Ninguém altera ou apaga.
create policy comprovantes_select on storage.objects for select to authenticated
  using (bucket_id = 'comprovantes' and app.is_member(app.try_uuid((storage.foldername(name))[1])));
create policy comprovantes_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'comprovantes' and app.can(app.try_uuid((storage.foldername(name))[1]), app.roles_operate()));

create policy identidade_select on storage.objects for select to authenticated
  using (bucket_id = 'identidade' and app.is_member(app.try_uuid((storage.foldername(name))[1])));
create policy identidade_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'identidade' and app.can(app.try_uuid((storage.foldername(name))[1]), array['admin']::public.member_role[]));

-- ====================================================================
-- migrations/20261024000500_indice_lancamentos.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 1 · 005 índice de lançamentos para busca e filtros
-- View com RLS do chamador (security_invoker): cada pessoa só vê a própria organização.

create view public.entry_index with (security_invoker = true) as
select
  e.id, e.organization_id, e.number, e.kind, e.status, e.description,
  e.cash_date, e.competence_date, e.due_date, e.origin, e.document_ref,
  e.cash_session_id, e.transfer_group_id, e.counterpart_account_id, e.reverses_entry_id, e.created_at, e.created_by,
  (sum(abs(l.amount_cents)) / 2)::bigint as amount_cents,
  coalesce(sum(l.amount_cents) filter (where la.kind = 'ativo'), 0)::bigint as cash_effect_cents,
  coalesce(array_agg(distinct la.financial_account_id) filter (where la.financial_account_id is not null), '{}') as account_ids,
  coalesce(array_agg(distinct la.category_id) filter (where la.category_id is not null), '{}') as category_ids,
  coalesce(array_agg(distinct l.fund_id) filter (where l.fund_id is not null), '{}') as fund_ids,
  coalesce(array_agg(distinct l.ministry_id) filter (where l.ministry_id is not null), '{}') as ministry_ids,
  coalesce(array_agg(distinct l.project_id) filter (where l.project_id is not null), '{}') as project_ids,
  string_agg(distinct la.name, ', ') filter (where la.kind = 'ativo') as account_names,
  string_agg(distinct la.name, ', ') filter (where la.kind in ('receita', 'despesa')) as category_names,
  bool_or(la.kind = 'transitoria') as touches_transit
from public.journal_entries e
join public.journal_lines l on l.entry_id = e.id
join public.ledger_accounts la on la.id = l.ledger_account_id
group by e.id;

comment on view public.entry_index is 'Um registro por lançamento, com valor (metade da soma absoluta das partidas = valor bruto), efeito no caixa e dimensões para filtro.';

revoke all on public.entry_index from anon;
grant select on public.entry_index to authenticated;

-- ====================================================================
-- migrations/20261024000600_permissoes_explicitas.sql
-- ====================================================================
-- Permissões explícitas para os papéis da API.
-- Não dependemos dos privilégios padrão do Supabase (que mudam entre projetos novos e antigos):
-- quem entra sem login (anon) não tem acesso a nada; quem está logado (authenticated) passa
-- sempre pelas políticas de RLS e pelas checagens de perfil dentro das funções.

revoke all on all tables in schema public from anon;
revoke execute on all functions in schema public from public, anon;

grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant execute on all functions in schema public to authenticated;

-- Colunas que ninguém altera direto pela API (só pelas funções).
revoke update on public.profiles from authenticated;
grant update (full_name) on public.profiles to authenticated;

-- ====================================================================
-- migrations/20261026000700_conciliacao.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 2 · 007 importação de extratos e conciliação
-- Cada movimento do extrato vira uma linha (statement_lines). A linha fica pendente até ser
-- casada com um lançamento existente, virar um lançamento novo ou ser ignorada com motivo.
-- Reimportar o mesmo arquivo não duplica nada: o id do movimento no banco é único por conta.

create table public.statement_imports (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  financial_account_id uuid not null,
  source text not null check (source in ('mercado_pago_extrato', 'mercado_pago_liberacoes', 'ofx')),
  file_name text not null check (length(file_name) between 1 and 200),
  file_sha256 text not null check (file_sha256 ~ '^[0-9a-f]{64}$'),
  period_start date,
  period_end date,
  lines_total integer not null default 0,
  lines_new integer not null default 0,
  opening_balance_cents bigint,               -- saldo inicial informado pelo banco no arquivo, quando houver
  closing_balance_cents bigint,               -- saldo final informado pelo banco
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  unique (organization_id, id),
  foreign key (organization_id, financial_account_id) references public.financial_accounts (organization_id, id)
);
create index statement_imports_account_idx on public.statement_imports (financial_account_id, created_at desc);

create table public.statement_lines (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  financial_account_id uuid not null,
  import_id uuid not null,
  external_id text not null check (length(external_id) between 1 and 120),
  occurred_at timestamptz,
  posted_date date not null,                  -- data do movimento no fuso da igreja
  available_date date,                        -- liberação do dinheiro, quando o provedor informa
  description text,
  kind text,                                  -- tipo informado pelo provedor (ex.: SETTLEMENT, REFUND, CREDIT)
  payment_method text,                        -- ex.: pix, qr
  gross_cents bigint,
  fee_cents bigint not null default 0 check (fee_cents >= 0),
  net_cents bigint not null check (net_cents <> 0),
  balance_after_cents bigint,                 -- saldo informado pelo banco depois do movimento
  status text not null default 'pendente' check (status in ('pendente', 'conciliado', 'ignorado')),
  entry_id uuid,
  created_entry boolean not null default false, -- o lançamento foi criado a partir desta linha
  ignore_reason text,
  resolved_at timestamptz,
  resolved_by uuid references auth.users (id),
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (financial_account_id, external_id),
  foreign key (organization_id, financial_account_id) references public.financial_accounts (organization_id, id),
  foreign key (organization_id, import_id) references public.statement_imports (organization_id, id),
  foreign key (organization_id, entry_id) references public.journal_entries (organization_id, id),
  check ((status = 'conciliado') = (entry_id is not null)),
  check (status <> 'ignorado' or length(trim(coalesce(ignore_reason, ''))) >= 3),
  check (gross_cents is null or net_cents < 0 or gross_cents - fee_cents = net_cents)
);
create index statement_lines_pending_idx on public.statement_lines (organization_id, financial_account_id, posted_date)
  where status = 'pendente';
-- Um lançamento concilia no máximo uma linha de extrato.
create unique index statement_lines_entry_unique on public.statement_lines (entry_id) where entry_id is not null;

alter table public.statement_imports enable row level security;
alter table public.statement_lines enable row level security;
create policy statement_imports_select on public.statement_imports for select to authenticated
  using (app.is_member(organization_id));
-- A descrição do extrato traz o nome de quem fez o Pix: só quem concilia ou audita vê as linhas.
create policy statement_lines_select on public.statement_lines for select to authenticated
  using (app.can(organization_id, array['admin', 'tesoureiro', 'operador', 'auditor']::public.member_role[]));
-- Sem políticas de escrita: tudo passa pelas funções abaixo.

create trigger audit_statement_imports after insert on public.statement_imports
  for each row execute function app.audit();
create trigger audit_statement_lines after update on public.statement_lines
  for each row execute function app.audit();

-- Estornar um lançamento devolve a linha do extrato para pendente.
create function app.release_statement_line() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'confirmado' and new.status = 'estornado' then
    update public.statement_lines
       set status = 'pendente', entry_id = null, created_entry = false, resolved_at = null, resolved_by = null
     where entry_id = new.id;
  end if;
  return new;
end $$;
create trigger journal_entries_release_statement after update on public.journal_entries
  for each row execute function app.release_statement_line();

-- Efeito de um lançamento no saldo de uma conta (débito na conta do razão = entrada).
create function app.entry_effect_on_account(p_entry uuid, p_account uuid) returns bigint
language sql stable security definer set search_path = '' as $$
  select coalesce(sum(l.amount_cents), 0)::bigint
  from public.journal_lines l
  join public.ledger_accounts a on a.id = l.ledger_account_id
  where l.entry_id = p_entry and a.financial_account_id = p_account
$$;

-- ---------------------------------------------------------------- importação
-- p_lines: [{external_id, occurred_at?, posted_date, available_date?, description?, kind?, payment_method?,
--            gross_cents?, fee_cents?, net_cents}]
create function public.import_statement(
  p_org uuid, p_account uuid, p_source text, p_file_name text, p_file_sha256 text, p_lines jsonb,
  p_opening_balance_cents bigint default null, p_closing_balance_cents bigint default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_import uuid;
  v_line jsonb;
  v_total integer := 0;
  v_new integer := 0;
  v_rows integer;
  v_net bigint;
  v_fee bigint;
  v_gross bigint;
begin
  perform app.require(p_org, app.roles_operate());
  perform app.ledger_of_account(p_org, p_account);
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'O arquivo não tem movimentos para importar.';
  end if;
  if jsonb_array_length(p_lines) > 5000 then
    raise exception 'Arquivo grande demais (máximo de 5.000 movimentos por vez). Exporte um período menor.';
  end if;

  insert into public.statement_imports (organization_id, financial_account_id, source, file_name, file_sha256,
    opening_balance_cents, closing_balance_cents, created_by)
  values (p_org, p_account, p_source, left(trim(p_file_name), 200), lower(p_file_sha256),
    p_opening_balance_cents, p_closing_balance_cents, auth.uid())
  returning id into v_import;

  for v_line in select * from jsonb_array_elements(p_lines) loop
    v_total := v_total + 1;
    v_net := (v_line ->> 'net_cents')::bigint;
    v_fee := coalesce((v_line ->> 'fee_cents')::bigint, 0);
    v_gross := (v_line ->> 'gross_cents')::bigint;
    if v_net is null or v_net = 0 then continue; end if;   -- movimentos de valor zero não afetam saldo
    if v_net > 0 and v_gross is not null and v_gross - v_fee <> v_net then
      raise exception 'Movimento % com valores inconsistentes (bruto − tarifa ≠ líquido).', v_line ->> 'external_id';
    end if;
    insert into public.statement_lines (
      organization_id, financial_account_id, import_id, external_id, occurred_at, posted_date, available_date,
      description, kind, payment_method, gross_cents, fee_cents, net_cents, balance_after_cents
    ) values (
      p_org, p_account, v_import, v_line ->> 'external_id', (v_line ->> 'occurred_at')::timestamptz,
      (v_line ->> 'posted_date')::date, (v_line ->> 'available_date')::date,
      left(nullif(trim(v_line ->> 'description'), ''), 240), left(v_line ->> 'kind', 40), left(v_line ->> 'payment_method', 40),
      case when v_net > 0 then v_gross end, case when v_net > 0 then v_fee else 0 end, v_net,
      (v_line ->> 'balance_after_cents')::bigint
    ) on conflict (financial_account_id, external_id) do nothing;
    get diagnostics v_rows = row_count;
    v_new := v_new + v_rows;
  end loop;

  update public.statement_imports
     set lines_total = v_total, lines_new = v_new,
         period_start = (select min((x ->> 'posted_date')::date) from jsonb_array_elements(p_lines) x),
         period_end = (select max((x ->> 'posted_date')::date) from jsonb_array_elements(p_lines) x)
   where id = v_import;

  return jsonb_build_object('import_id', v_import, 'total', v_total, 'new', v_new, 'duplicate', v_total - v_new);
end $$;

-- ---------------------------------------------------------------- conciliação
create function app.lock_pending_line(p_line uuid) returns public.statement_lines
language plpgsql security definer set search_path = '' as $$
declare s public.statement_lines;
begin
  select * into s from public.statement_lines where id = p_line for update;
  if s.id is null then raise exception 'Movimento do extrato não encontrado.'; end if;
  perform app.require(s.organization_id, app.roles_operate());
  if s.status <> 'pendente' then raise exception 'Este movimento já foi resolvido.'; end if;
  return s;
end $$;

-- Casa a linha com um lançamento que já existe (ex.: lançado à mão antes da importação).
create function public.reconcile_statement_line(p_line uuid, p_entry uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  s public.statement_lines;
  e public.journal_entries;
begin
  s := app.lock_pending_line(p_line);
  select * into e from public.journal_entries where id = p_entry and organization_id = s.organization_id;
  if e.id is null then raise exception 'Lançamento não encontrado.'; end if;
  if e.status <> 'confirmado' then raise exception 'Só é possível conciliar lançamentos confirmados.'; end if;
  if e.kind = 'estorno' then raise exception 'Estornos não são conciliados com o extrato.'; end if;
  if app.entry_effect_on_account(e.id, s.financial_account_id) <> s.net_cents then
    raise exception 'O valor do lançamento nesta conta não bate com o do extrato.';
  end if;
  if exists (select 1 from public.statement_lines where entry_id = e.id) then
    raise exception 'Este lançamento já está conciliado com outro movimento.';
  end if;
  update public.statement_lines
     set status = 'conciliado', entry_id = e.id, created_entry = false, resolved_at = now(), resolved_by = auth.uid()
   where id = s.id;
end $$;

-- Cria lançamentos a partir das linhas pendentes, todas com a mesma classificação.
-- Entradas viram receita (bruto, com a tarifa separada); saídas viram despesa.
create function public.post_statement_lines(
  p_org uuid, p_line_ids uuid[], p_category_id uuid, p_description text,
  p_fund_id uuid default null, p_ministry_id uuid default null, p_project_id uuid default null,
  p_payment_method_id uuid default null
) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  s public.statement_lines;
  v_kind public.category_kind;
  v_opening date;
  v_dims jsonb;
  v_lines jsonb;
  v_entry uuid;
  v_gross bigint;
  v_count integer := 0;
begin
  perform app.require(p_org, app.roles_operate());
  if p_line_ids is null or cardinality(p_line_ids) = 0 then raise exception 'Selecione ao menos um movimento.'; end if;
  if length(trim(coalesce(p_description, ''))) < 2 then raise exception 'Informe a descrição.'; end if;
  select kind into v_kind from public.categories where id = p_category_id and organization_id = p_org;
  if v_kind is null then raise exception 'Categoria não encontrada.'; end if;
  v_dims := jsonb_strip_nulls(jsonb_build_object('fund_id', p_fund_id, 'ministry_id', p_ministry_id, 'project_id', p_project_id));

  foreach v_id in array p_line_ids loop
    s := app.lock_pending_line(v_id);
    if s.organization_id <> p_org then raise exception 'Movimento de outra organização.'; end if;
    if (s.net_cents > 0) <> (v_kind = 'receita') then
      raise exception 'O movimento de % é % e a categoria é de %. Selecione só entradas ou só saídas.',
        to_char(s.posted_date, 'DD/MM/YYYY'), case when s.net_cents > 0 then 'uma entrada' else 'uma saída' end, v_kind;
    end if;
    select opening_date into v_opening from public.financial_accounts where id = s.financial_account_id;
    if s.posted_date < v_opening then
      raise exception 'O movimento de % é anterior ao saldo inicial da conta (%). Ignore-o: ele já está no saldo inicial.',
        to_char(s.posted_date, 'DD/MM/YYYY'), to_char(v_opening, 'DD/MM/YYYY');
    end if;

    if s.net_cents > 0 then
      v_gross := coalesce(s.gross_cents, s.net_cents);
      v_lines := jsonb_build_array(
        jsonb_build_object('ledger_account_id', app.ledger_of_account(p_org, s.financial_account_id), 'amount_cents', s.net_cents),
        jsonb_build_object('ledger_account_id', app.ledger_of_category(p_org, p_category_id, 'receita'), 'amount_cents', -v_gross) || v_dims);
      if s.fee_cents > 0 then
        v_lines := v_lines || jsonb_build_array(jsonb_build_object(
          'ledger_account_id', app.ledger_of_category(p_org, app.category_system(p_org, 'tarifas'), 'despesa'),
          'amount_cents', s.fee_cents, 'memo', 'Tarifa do recebimento') || (v_dims - 'fund_id'));
      end if;
    else
      v_lines := jsonb_build_array(
        jsonb_build_object('ledger_account_id', app.ledger_of_account(p_org, s.financial_account_id), 'amount_cents', s.net_cents),
        jsonb_build_object('ledger_account_id', app.ledger_of_category(p_org, p_category_id, 'despesa'), 'amount_cents', -s.net_cents) || v_dims);
    end if;

    v_entry := app.insert_entry(p_org, jsonb_build_object(
      'kind', case when s.net_cents > 0 then 'receita' else 'despesa' end,
      'description', trim(p_description),
      'competence_date', s.posted_date, 'cash_date', s.posted_date,
      'available_date', case when s.available_date >= s.posted_date then s.available_date end,
      'origin', 'importacao', 'payment_method_id', p_payment_method_id,
      'document_ref', left(s.external_id, 80)), v_lines);

    update public.statement_lines
       set status = 'conciliado', entry_id = v_entry, created_entry = true, resolved_at = now(), resolved_by = auth.uid()
     where id = s.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

create function public.ignore_statement_lines(p_line_ids uuid[], p_reason text) returns integer
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_count integer := 0;
begin
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'Informe o motivo (ao menos 3 letras).'; end if;
  foreach v_id in array coalesce(p_line_ids, '{}') loop
    perform app.lock_pending_line(v_id);
    update public.statement_lines
       set status = 'ignorado', ignore_reason = left(trim(p_reason), 240), resolved_at = now(), resolved_by = auth.uid()
     where id = v_id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

-- Desfaz um "ignorar" ou uma conciliação com lançamento já existente.
-- Linha que gerou o próprio lançamento volta a pendente só pelo estorno desse lançamento.
create function public.reopen_statement_line(p_line uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.statement_lines;
begin
  select * into s from public.statement_lines where id = p_line for update;
  if s.id is null then raise exception 'Movimento do extrato não encontrado.'; end if;
  perform app.require(s.organization_id, app.roles_manage());
  if s.status = 'pendente' then return; end if;
  if s.created_entry then
    raise exception 'Este movimento gerou o lançamento. Para desfazer, estorne o lançamento.';
  end if;
  update public.statement_lines
     set status = 'pendente', entry_id = null, ignore_reason = null, resolved_at = null, resolved_by = null
   where id = s.id;
end $$;

-- Lançamentos que podem corresponder à linha: mesma conta, mesmo valor, até 5 dias de distância, ainda sem conciliação.
create function public.statement_match_candidates(p_line uuid)
returns table (entry_id uuid, number bigint, cash_date date, description text, kind public.entry_kind, days_apart integer)
language sql stable security invoker set search_path = '' as $$
  select e.id, e.number, e.cash_date, e.description, e.kind, abs(e.cash_date - s.posted_date)
  from public.statement_lines s
  join public.journal_entries e on e.organization_id = s.organization_id
  where s.id = p_line
    and e.status = 'confirmado' and e.kind not in ('estorno', 'saldo_inicial')
    and e.cash_date between s.posted_date - 5 and s.posted_date + 5
    and not exists (select 1 from public.statement_lines o where o.entry_id = e.id)
    and app.entry_effect_on_account(e.id, s.financial_account_id) = s.net_cents
  order by abs(e.cash_date - s.posted_date), e.number
  limit 10
$$;

-- Sugestões para todas as linhas pendentes de uma conta (até 3 por linha), numa consulta só.
create function public.statement_match_candidates_for_account(p_account uuid)
returns table (line_id uuid, entry_id uuid, number bigint, cash_date date, description text, days_apart integer)
language sql stable security invoker set search_path = '' as $$
  select x.line_id, x.entry_id, x.number, x.cash_date, x.description, x.days_apart
  from (
    select s.id as line_id, e.id as entry_id, e.number, e.cash_date, e.description,
      abs(e.cash_date - s.posted_date) as days_apart,
      row_number() over (partition by s.id order by abs(e.cash_date - s.posted_date), e.number) as rn
    from public.statement_lines s
    join public.journal_lines jl on jl.organization_id = s.organization_id and jl.amount_cents = s.net_cents
    join public.ledger_accounts la on la.id = jl.ledger_account_id and la.financial_account_id = s.financial_account_id
    join public.journal_entries e on e.id = jl.entry_id
    where s.financial_account_id = p_account and s.status = 'pendente'
      and e.status = 'confirmado' and e.kind not in ('estorno', 'saldo_inicial')
      and e.cash_date between s.posted_date - 5 and s.posted_date + 5
      and not exists (select 1 from public.statement_lines o where o.entry_id = e.id)
      and app.entry_effect_on_account(e.id, s.financial_account_id) = s.net_cents
  ) x
  where x.rn <= 3
$$;

-- Resumo por conta para a tela de conciliação e o painel.
create function public.reconciliation_summary(p_org uuid)
returns table (financial_account_id uuid, pending integer, pending_in_cents bigint, pending_out_cents bigint,
               reconciled integer, ignored integer, last_line_date date, last_import_at timestamptz)
language sql stable security invoker set search_path = '' as $$
  select a.id,
    count(*) filter (where s.status = 'pendente')::integer,
    coalesce(sum(s.net_cents) filter (where s.status = 'pendente' and s.net_cents > 0), 0)::bigint,
    coalesce(-sum(s.net_cents) filter (where s.status = 'pendente' and s.net_cents < 0), 0)::bigint,
    count(*) filter (where s.status = 'conciliado')::integer,
    count(*) filter (where s.status = 'ignorado')::integer,
    max(s.posted_date),
    (select max(i.created_at) from public.statement_imports i where i.financial_account_id = a.id)
  from public.financial_accounts a
  left join public.statement_lines s on s.financial_account_id = a.id
  where a.organization_id = p_org
  group by a.id
$$;

-- ---------------------------------------------------------------- permissões
grant select on public.statement_imports, public.statement_lines to authenticated;
revoke all on public.statement_imports, public.statement_lines from anon;
grant execute on all functions in schema app to authenticated;
do $$
declare f text;
begin
  foreach f in array array[
    'import_statement(uuid, uuid, text, text, text, jsonb, bigint, bigint)',
    'reconcile_statement_line(uuid, uuid)',
    'post_statement_lines(uuid, uuid[], uuid, text, uuid, uuid, uuid, uuid)',
    'ignore_statement_lines(uuid[], text)',
    'reopen_statement_line(uuid)',
    'statement_match_candidates(uuid)',
    'statement_match_candidates_for_account(uuid)',
    'reconciliation_summary(uuid)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ====================================================================
-- migrations/20261026000800_desfazer_importacao.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 2 · 008 desfazer importação de extrato
-- Para quando o arquivo foi importado na conta errada ou era o arquivo errado.
-- Só desfaz se nenhum movimento daquela importação foi lançado, casado ou ignorado:
-- o que já foi resolvido precisa voltar para pendente antes (ou ter o lançamento estornado).
-- Movimentos que já tinham vindo numa importação anterior não pertencem a esta e ficam.

create trigger audit_statement_imports_delete after delete on public.statement_imports
  for each row execute function app.audit();

create function public.undo_statement_import(p_import uuid) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  i public.statement_imports;
  v_resolved integer;
  v_removed integer;
begin
  select * into i from public.statement_imports where id = p_import for update;
  if i.id is null then raise exception 'Importação não encontrada.'; end if;
  perform app.require(i.organization_id, app.roles_operate());

  perform 1 from public.statement_lines where import_id = i.id for update;
  select count(*) into v_resolved from public.statement_lines where import_id = i.id and status <> 'pendente';
  if v_resolved > 0 then
    raise exception '% movimento(s) desta importação já foram lançados, casados ou ignorados. Volte-os para pendente (ou estorne os lançamentos) antes de desfazer.', v_resolved;
  end if;

  delete from public.statement_lines where import_id = i.id;
  get diagnostics v_removed = row_count;
  perform set_config('app.audit_reason', format('Importação desfeita (%s): %s movimento(s) removido(s)', i.file_name, v_removed), true);
  delete from public.statement_imports where id = i.id;
  perform set_config('app.audit_reason', '', true);
  return v_removed;
end $$;

revoke execute on function public.undo_statement_import(uuid) from public, anon;
grant execute on function public.undo_statement_import(uuid) to authenticated;

-- ====================================================================
-- migrations/20261026000900_integracao_mercado_pago.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 3 · 009 integração com o Mercado Pago
-- O sistema pede ao Mercado Pago o relatório da conta (o mesmo do arquivo de liberações) e importa
-- os movimentos na conciliação, como se alguém tivesse enviado o arquivo. Nada é lançado sozinho:
-- os movimentos chegam como pendentes e alguém do financeiro decide o que fazer com cada um.
-- O token de acesso NUNCA fica no banco: fica nas variáveis de ambiente da Vercel
-- (MERCADOPAGO_ACCESS_TOKEN_1, _2...). Aqui só se guarda qual número cada conta usa.

alter table public.statement_imports drop constraint statement_imports_source_check;
alter table public.statement_imports add constraint statement_imports_source_check
  check (source in ('mercado_pago_extrato', 'mercado_pago_liberacoes', 'ofx', 'mercado_pago_api'));

create table public.integrations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  financial_account_id uuid not null unique,
  provider public.account_provider not null check (provider = 'mercado_pago'),
  credential_slot smallint not null check (credential_slot between 1 and 4),
  enabled boolean not null default true,
  synced_until timestamptz,                  -- fim do último período pedido ao provedor
  last_run_at timestamptz,
  last_status text check (last_status in ('ok', 'aguardando', 'erro')),
  last_message text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id),
  unique (organization_id, id),
  unique (organization_id, credential_slot),
  foreign key (organization_id, financial_account_id) references public.financial_accounts (organization_id, id)
);

create table public.integration_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  integration_id uuid not null,
  started_at timestamptz not null default now(),
  trigger text not null check (trigger in ('agendado', 'manual')),
  status text not null check (status in ('ok', 'aguardando', 'erro')),
  message text,
  lines_new integer not null default 0,
  requested_by uuid references auth.users (id),
  foreign key (organization_id, integration_id) references public.integrations (organization_id, id) on delete cascade
);
create index integration_runs_recent_idx on public.integration_runs (integration_id, started_at desc);

alter table public.integrations enable row level security;
alter table public.integration_runs enable row level security;
create policy integrations_select on public.integrations for select to authenticated
  using (app.is_member(organization_id));
create policy integration_runs_select on public.integration_runs for select to authenticated
  using (app.is_member(organization_id));
-- Sem políticas de escrita: a configuração passa por set_integration e a sincronização
-- roda no servidor com a chave service_role.

create trigger audit_integrations after insert or update or delete on public.integrations
  for each row execute function app.audit();

-- ---------------------------------------------------------------- importação (núcleo comum)
-- Mesma regra da importação por arquivo; a checagem de quem pode importar fica em quem chama.
create function app.import_statement_core(
  p_org uuid, p_account uuid, p_source text, p_file_name text, p_file_sha256 text, p_lines jsonb,
  p_opening_balance_cents bigint, p_closing_balance_cents bigint
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_import uuid;
  v_line jsonb;
  v_total integer := 0;
  v_new integer := 0;
  v_rows integer;
  v_net bigint;
  v_fee bigint;
  v_gross bigint;
begin
  perform app.ledger_of_account(p_org, p_account);
  if jsonb_typeof(p_lines) <> 'array' or jsonb_array_length(p_lines) = 0 then
    raise exception 'O arquivo não tem movimentos para importar.';
  end if;
  if jsonb_array_length(p_lines) > 5000 then
    raise exception 'Arquivo grande demais (máximo de 5.000 movimentos por vez). Exporte um período menor.';
  end if;

  insert into public.statement_imports (organization_id, financial_account_id, source, file_name, file_sha256,
    opening_balance_cents, closing_balance_cents, created_by)
  values (p_org, p_account, p_source, left(trim(p_file_name), 200), lower(p_file_sha256),
    p_opening_balance_cents, p_closing_balance_cents, auth.uid())
  returning id into v_import;

  for v_line in select * from jsonb_array_elements(p_lines) loop
    v_total := v_total + 1;
    v_net := (v_line ->> 'net_cents')::bigint;
    v_fee := coalesce((v_line ->> 'fee_cents')::bigint, 0);
    v_gross := (v_line ->> 'gross_cents')::bigint;
    if v_net is null or v_net = 0 then continue; end if;   -- movimentos de valor zero não afetam saldo
    if v_net > 0 and v_gross is not null and v_gross - v_fee <> v_net then
      raise exception 'Movimento % com valores inconsistentes (bruto − tarifa ≠ líquido).', v_line ->> 'external_id';
    end if;
    insert into public.statement_lines (
      organization_id, financial_account_id, import_id, external_id, occurred_at, posted_date, available_date,
      description, kind, payment_method, gross_cents, fee_cents, net_cents, balance_after_cents
    ) values (
      p_org, p_account, v_import, v_line ->> 'external_id', (v_line ->> 'occurred_at')::timestamptz,
      (v_line ->> 'posted_date')::date, (v_line ->> 'available_date')::date,
      left(nullif(trim(v_line ->> 'description'), ''), 240), left(v_line ->> 'kind', 40), left(v_line ->> 'payment_method', 40),
      case when v_net > 0 then v_gross end, case when v_net > 0 then v_fee else 0 end, v_net,
      (v_line ->> 'balance_after_cents')::bigint
    ) on conflict (financial_account_id, external_id) do nothing;
    get diagnostics v_rows = row_count;
    v_new := v_new + v_rows;
  end loop;

  update public.statement_imports
     set lines_total = v_total, lines_new = v_new,
         period_start = (select min((x ->> 'posted_date')::date) from jsonb_array_elements(p_lines) x),
         period_end = (select max((x ->> 'posted_date')::date) from jsonb_array_elements(p_lines) x)
   where id = v_import;

  return jsonb_build_object('import_id', v_import, 'total', v_total, 'new', v_new, 'duplicate', v_total - v_new);
end $$;

create or replace function public.import_statement(
  p_org uuid, p_account uuid, p_source text, p_file_name text, p_file_sha256 text, p_lines jsonb,
  p_opening_balance_cents bigint default null, p_closing_balance_cents bigint default null
) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, app.roles_operate());
  if p_source = 'mercado_pago_api' then raise exception 'Origem reservada para a integração.'; end if;
  return app.import_statement_core(p_org, p_account, p_source, p_file_name, p_file_sha256, p_lines,
    p_opening_balance_cents, p_closing_balance_cents);
end $$;

-- ---------------------------------------------------------------- configuração
create function public.set_integration(p_org uuid, p_account uuid, p_slot smallint, p_enabled boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_provider public.account_provider; v_id uuid;
begin
  perform app.require(p_org, app.roles_manage());
  select provider into v_provider from public.financial_accounts where id = p_account and organization_id = p_org;
  if v_provider is null then raise exception 'Conta financeira não encontrada.'; end if;
  if v_provider <> 'mercado_pago' then raise exception 'Por enquanto só contas do Mercado Pago têm integração.'; end if;
  if p_slot is null or p_slot not between 1 and 4 then raise exception 'Escolha o número do token (1 a 4).'; end if;
  if exists (select 1 from public.integrations where organization_id = p_org and credential_slot = p_slot and financial_account_id <> p_account) then
    raise exception 'O token % já está ligado a outra conta.', p_slot;
  end if;
  insert into public.integrations (organization_id, financial_account_id, provider, credential_slot, enabled, created_by)
  values (p_org, p_account, 'mercado_pago', p_slot, coalesce(p_enabled, true), auth.uid())
  on conflict (financial_account_id) do update set credential_slot = excluded.credential_slot, enabled = excluded.enabled
  returning id into v_id;
  return v_id;
end $$;

-- ---------------------------------------------------------------- funções só do servidor (service_role)
create function public.integration_import(
  p_integration uuid, p_file_name text, p_file_sha256 text, p_lines jsonb
) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare i public.integrations;
begin
  select * into i from public.integrations where id = p_integration;
  if i.id is null or not i.enabled then raise exception 'Integração desativada ou inexistente.'; end if;
  -- O mesmo relatório baixado duas vezes não cria outra importação.
  if exists (select 1 from public.statement_imports
             where financial_account_id = i.financial_account_id and source = 'mercado_pago_api' and file_name = left(trim(p_file_name), 200)) then
    return jsonb_build_object('import_id', null, 'total', 0, 'new', 0, 'duplicate', 0, 'skipped', true);
  end if;
  if jsonb_array_length(coalesce(p_lines, '[]'::jsonb)) = 0 then
    return jsonb_build_object('import_id', null, 'total', 0, 'new', 0, 'duplicate', 0);
  end if;
  return app.import_statement_core(i.organization_id, i.financial_account_id, 'mercado_pago_api', p_file_name, p_file_sha256, p_lines, null, null);
end $$;

create function public.integration_record_run(
  p_integration uuid, p_trigger text, p_status text, p_message text, p_lines_new integer,
  p_synced_until timestamptz default null, p_requested_by uuid default null
) returns void
language plpgsql security definer set search_path = '' as $$
declare i public.integrations;
begin
  select * into i from public.integrations where id = p_integration for update;
  if i.id is null then raise exception 'Integração inexistente.'; end if;
  insert into public.integration_runs (organization_id, integration_id, trigger, status, message, lines_new, requested_by)
  values (i.organization_id, i.id, p_trigger, p_status, left(p_message, 500), coalesce(p_lines_new, 0), p_requested_by);
  update public.integrations
     set last_run_at = now(), last_status = p_status, last_message = left(p_message, 500),
         synced_until = greatest(synced_until, p_synced_until)
   where id = i.id;
  -- Mantém só as últimas 60 execuções por integração.
  delete from public.integration_runs where integration_id = i.id and id not in (
    select id from public.integration_runs where integration_id = i.id order by started_at desc limit 60);
end $$;

-- ---------------------------------------------------------------- permissões
grant select on public.integrations, public.integration_runs to authenticated;
revoke all on public.integrations, public.integration_runs from anon;
revoke execute on function app.import_statement_core(uuid, uuid, text, text, text, jsonb, bigint, bigint) from public, anon, authenticated;
revoke execute on function public.set_integration(uuid, uuid, smallint, boolean) from public, anon;
grant execute on function public.set_integration(uuid, uuid, smallint, boolean) to authenticated;
do $$
declare f text;
begin
  foreach f in array array[
    'integration_import(uuid, text, text, jsonb)',
    'integration_record_run(uuid, text, text, text, integer, timestamptz, uuid)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;
grant usage on schema public to service_role;
grant select on public.integrations, public.financial_accounts, public.organizations to service_role;
-- A sincronização confere quais relatórios já entraram, para não baixar de novo.
grant select (id, financial_account_id, source, file_name) on public.statement_imports to service_role;

-- ====================================================================
-- migrations/20261026001000_fase4_contas_orcamento.sql
-- ====================================================================
-- Financeiro da Igreja · Fase 4 · contas a pagar e a receber, aprovação de despesas,
-- orçamento por categoria e conferência do fechamento mensal.
-- Uma conta a pagar/receber é só uma previsão: o lançamento no razão nasce quando ela é paga/recebida.

-- ---------------------------------------------------------------- aprovação
-- null = despesas não precisam de aprovação; 0 = todas precisam; > 0 = a partir deste valor.
alter table public.organizations
  add column approval_threshold_cents bigint check (approval_threshold_cents is null or approval_threshold_cents >= 0);
comment on column public.organizations.approval_threshold_cents is
  'Contas a pagar a partir deste valor precisam de aprovação antes do pagamento (null = sem aprovação).';

create function app.roles_approve() returns public.member_role[] language sql immutable as $$
  select array['admin', 'tesoureiro', 'aprovador']::public.member_role[] $$;

-- ---------------------------------------------------------------- contas a pagar e a receber
create table public.bills (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  kind text not null check (kind in ('pagar', 'receber')),
  description text not null check (length(trim(description)) between 2 and 240),
  amount_cents bigint not null check (amount_cents > 0),
  due_date date not null,
  competence_date date not null,
  category_id uuid not null,
  financial_account_id uuid,              -- conta prevista para pagar/receber
  contact_id uuid,
  fund_id uuid,
  ministry_id uuid,
  project_id uuid,
  cost_center_id uuid,
  document_ref text,
  notes text,
  series_id uuid,                         -- contas repetidas (mensais) da mesma série
  series_no smallint,
  series_total smallint,
  status text not null default 'aberta' check (status in ('aberta', 'paga', 'cancelada')),
  approval_status text not null default 'dispensada' check (approval_status in ('dispensada', 'pendente', 'aprovada', 'recusada')),
  decided_by uuid references auth.users (id),
  decided_at timestamptz,
  decision_notes text,
  paid_entry_id uuid,
  paid_date date,
  canceled_reason text,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) default auth.uid(),
  unique (organization_id, id),
  foreign key (organization_id, category_id) references public.categories (organization_id, id),
  foreign key (organization_id, financial_account_id) references public.financial_accounts (organization_id, id),
  foreign key (organization_id, contact_id) references public.contacts (organization_id, id),
  foreign key (organization_id, fund_id) references public.funds (organization_id, id),
  foreign key (organization_id, ministry_id) references public.ministries (organization_id, id),
  foreign key (organization_id, project_id) references public.projects (organization_id, id),
  foreign key (organization_id, cost_center_id) references public.cost_centers (organization_id, id),
  foreign key (organization_id, paid_entry_id) references public.journal_entries (organization_id, id),
  check ((status = 'paga') = (paid_entry_id is not null)),
  check (status <> 'cancelada' or length(trim(coalesce(canceled_reason, ''))) >= 5),
  check (kind = 'pagar' or approval_status = 'dispensada')
);
create index bills_open_idx on public.bills (organization_id, kind, due_date) where status = 'aberta';
create index bills_series_idx on public.bills (series_id) where series_id is not null;
create unique index bills_paid_entry_unique on public.bills (paid_entry_id) where paid_entry_id is not null;

alter table public.bills enable row level security;
create policy bills_select on public.bills for select to authenticated using (app.is_member(organization_id));
-- Sem políticas de escrita: contas só mudam pelas funções abaixo.
create trigger audit_bills after insert or update or delete on public.bills
  for each row execute function app.audit();

create function app.bill_needs_approval(p_org uuid, p_kind text, p_amount bigint) returns boolean
language sql stable security definer set search_path = '' as $$
  select p_kind = 'pagar' and coalesce(p_amount >= (select o.approval_threshold_cents from public.organizations o where o.id = p_org), false)
$$;

-- Cria a conta (ou a série mensal, com p_repeat > 1). Retorna quantas contas foram criadas.
create function public.create_bill(
  p_org uuid,
  p_kind text,
  p_description text,
  p_amount_cents bigint,
  p_due_date date,
  p_category_id uuid,
  p_competence_date date default null,
  p_account_id uuid default null,
  p_contact_id uuid default null,
  p_fund_id uuid default null,
  p_ministry_id uuid default null,
  p_project_id uuid default null,
  p_cost_center_id uuid default null,
  p_document_ref text default null,
  p_notes text default null,
  p_repeat integer default 1
) returns integer
language plpgsql security definer set search_path = '' as $$
declare
  v_series uuid;
  v_competence date := coalesce(p_competence_date, p_due_date);
  v_needs boolean;
  i integer;
begin
  perform app.require(p_org, app.roles_operate());
  if p_kind not in ('pagar', 'receber') then raise exception 'Tipo de conta inválido.'; end if;
  perform app.check_positive(p_amount_cents);
  if p_due_date is null then raise exception 'Informe o vencimento.'; end if;
  if coalesce(p_repeat, 1) not between 1 and 36 then raise exception 'Repita de 1 a 36 meses.'; end if;
  perform app.ledger_of_category(p_org, p_category_id, case when p_kind = 'pagar' then 'despesa' else 'receita' end::public.category_kind);
  if p_account_id is not null then perform app.ledger_of_account(p_org, p_account_id); end if;
  if p_kind = 'receber' and p_contact_id is not null then
    raise exception 'Fornecedor/favorecido só se aplica a contas a pagar.';
  end if;

  v_needs := app.bill_needs_approval(p_org, p_kind, p_amount_cents);
  if p_repeat > 1 then v_series := gen_random_uuid(); end if;

  for i in 0 .. coalesce(p_repeat, 1) - 1 loop
    insert into public.bills (
      organization_id, kind, description, amount_cents, due_date, competence_date, category_id,
      financial_account_id, contact_id, fund_id, ministry_id, project_id, cost_center_id,
      document_ref, notes, series_id, series_no, series_total, approval_status
    ) values (
      p_org, p_kind,
      trim(p_description) || case when p_repeat > 1 then format(' (%s/%s)', i + 1, p_repeat) else '' end,
      p_amount_cents,
      (p_due_date + make_interval(months => i))::date,
      (v_competence + make_interval(months => i))::date,
      p_category_id, p_account_id, p_contact_id, p_fund_id, p_ministry_id, p_project_id, p_cost_center_id,
      nullif(trim(p_document_ref), ''), nullif(trim(p_notes), ''),
      v_series, case when p_repeat > 1 then i + 1 end, case when p_repeat > 1 then p_repeat end,
      case when v_needs then 'pendente' else 'dispensada' end
    );
  end loop;
  return coalesce(p_repeat, 1);
end $$;

-- Ajusta descrição, valor e vencimento de uma conta em aberto. Mudar o valor pede nova aprovação.
create function public.update_bill(p_bill uuid, p_description text, p_amount_cents bigint, p_due_date date)
returns void
language plpgsql security definer set search_path = '' as $$
declare b public.bills;
begin
  select * into b from public.bills where id = p_bill for update;
  if b.id is null then raise exception 'Conta não encontrada.'; end if;
  perform app.require(b.organization_id, app.roles_operate());
  if b.status <> 'aberta' then raise exception 'Só contas em aberto podem ser alteradas.'; end if;
  perform app.check_positive(p_amount_cents);
  if p_due_date is null then raise exception 'Informe o vencimento.'; end if;
  update public.bills set
    description = trim(p_description),
    amount_cents = p_amount_cents,
    due_date = p_due_date,
    approval_status = case
      when b.kind <> 'pagar' then 'dispensada'
      when p_amount_cents = b.amount_cents and b.approval_status <> 'recusada' then b.approval_status
      when app.bill_needs_approval(b.organization_id, b.kind, p_amount_cents) then 'pendente'
      else 'dispensada' end,
    decided_by = case when p_amount_cents = b.amount_cents and b.approval_status <> 'recusada' then b.decided_by end,
    decided_at = case when p_amount_cents = b.amount_cents and b.approval_status <> 'recusada' then b.decided_at end,
    decision_notes = case when p_amount_cents = b.amount_cents and b.approval_status <> 'recusada' then b.decision_notes end
  where id = p_bill;
end $$;

-- Aprova ou recusa uma despesa. Quem cadastrou a conta não aprova a própria conta.
create function public.decide_bill(p_bill uuid, p_approve boolean, p_notes text default null)
returns void
language plpgsql security definer set search_path = '' as $$
declare b public.bills;
begin
  select * into b from public.bills where id = p_bill for update;
  if b.id is null then raise exception 'Conta não encontrada.'; end if;
  perform app.require(b.organization_id, app.roles_approve());
  if b.status <> 'aberta' or b.approval_status <> 'pendente' then
    raise exception 'Esta conta não está aguardando aprovação.';
  end if;
  if b.created_by = auth.uid() then
    raise exception 'Quem cadastrou a conta não pode aprová-la. Peça para outra pessoa.' using errcode = '42501';
  end if;
  if not p_approve and length(trim(coalesce(p_notes, ''))) < 5 then
    raise exception 'Explique o motivo da recusa (mínimo 5 caracteres).';
  end if;
  update public.bills set
    approval_status = case when p_approve then 'aprovada' else 'recusada' end,
    decided_by = auth.uid(), decided_at = now(), decision_notes = nullif(trim(p_notes), '')
  where id = p_bill;
end $$;

-- Paga/recebe: cria o lançamento (despesa ou receita) e marca a conta como paga.
create function public.pay_bill(
  p_bill uuid,
  p_account_id uuid,
  p_paid_date date,
  p_amount_cents bigint default null,
  p_fee_cents bigint default 0,
  p_payment_method_id uuid default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  b public.bills;
  v_amount bigint;
  v_entry uuid;
  v_session uuid;
begin
  select * into b from public.bills where id = p_bill for update;
  if b.id is null then raise exception 'Conta não encontrada.'; end if;
  perform app.require(b.organization_id, app.roles_operate());
  if b.status = 'paga' then raise exception 'Esta conta já foi paga.'; end if;
  if b.status = 'cancelada' then raise exception 'Esta conta foi cancelada.'; end if;
  if b.approval_status = 'pendente' then raise exception 'Esta despesa ainda aguarda aprovação.'; end if;
  if b.approval_status = 'recusada' then raise exception 'Esta despesa foi recusada. Ajuste ou cancele a conta.'; end if;
  if p_paid_date is null then raise exception 'Informe a data do pagamento.'; end if;
  v_amount := coalesce(p_amount_cents, b.amount_cents);
  perform app.check_positive(v_amount);
  if b.approval_status = 'aprovada' and v_amount > b.amount_cents then
    raise exception 'O valor pago passa do valor aprovado. Ajuste a conta para pedir nova aprovação.';
  end if;

  -- Pagamento em dinheiro entra no caixa aberto, como qualquer movimento do caixa físico.
  if exists (select 1 from public.financial_accounts f where f.id = p_account_id and f.organization_id = b.organization_id and f.kind = 'caixa_fisico') then
    select s.id into v_session from public.cash_sessions s where s.account_id = p_account_id and s.status = 'aberto';
    if v_session is null then raise exception 'Abra o caixa físico antes de pagar ou receber em dinheiro.'; end if;
  end if;

  if b.kind = 'pagar' then
    v_entry := public.post_expense(
      b.organization_id, p_account_id,
      jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        'category_id', b.category_id, 'amount_cents', v_amount, 'fund_id', b.fund_id, 'ministry_id', b.ministry_id,
        'project_id', b.project_id, 'cost_center_id', b.cost_center_id))),
      p_paid_date, b.description, b.competence_date, b.due_date, b.contact_id, p_payment_method_id,
      b.document_ref, v_session, b.notes);
  else
    v_entry := public.post_income(
      b.organization_id, p_account_id, b.category_id, v_amount, p_paid_date, b.description, b.competence_date,
      coalesce(p_fee_cents, 0), b.fund_id, b.ministry_id, b.project_id, b.cost_center_id, null, p_payment_method_id,
      b.document_ref, v_session, null, b.notes);
  end if;

  update public.bills set status = 'paga', paid_entry_id = v_entry, paid_date = p_paid_date where id = p_bill;
  return v_entry;
end $$;

-- Cancela a conta (e, se pedido, as próximas da mesma série que ainda estão em aberto).
create function public.cancel_bill(p_bill uuid, p_reason text, p_rest_of_series boolean default false)
returns integer
language plpgsql security definer set search_path = '' as $$
declare b public.bills; v_count integer;
begin
  select * into b from public.bills where id = p_bill;
  if b.id is null then raise exception 'Conta não encontrada.'; end if;
  perform app.require(b.organization_id, app.roles_operate());
  if b.status <> 'aberta' then raise exception 'Só contas em aberto podem ser canceladas.'; end if;
  if length(trim(coalesce(p_reason, ''))) < 5 then raise exception 'Explique o motivo do cancelamento (mínimo 5 caracteres).'; end if;
  perform set_config('app.audit_reason', trim(p_reason), true);
  update public.bills set status = 'cancelada', canceled_reason = trim(p_reason)
  where status = 'aberta' and (
    id = p_bill or (p_rest_of_series and b.series_id is not null and series_id = b.series_id and due_date >= b.due_date));
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- Estornar o lançamento do pagamento devolve a conta para "em aberto".
create function app.reopen_bill_on_reversal() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.status = 'confirmado' and new.status = 'estornado' then
    update public.bills set status = 'aberta', paid_entry_id = null, paid_date = null where paid_entry_id = new.id;
  end if;
  return null;
end $$;
create trigger journal_entries_reopen_bill after update of status on public.journal_entries
  for each row execute function app.reopen_bill_on_reversal();

-- Números da visão geral: vencidas, próximos 7 dias e aguardando aprovação.
create function public.bills_summary(p_org uuid)
returns table (
  overdue_pay_cents bigint, overdue_pay_count bigint,
  week_pay_cents bigint, week_pay_count bigint,
  overdue_receive_cents bigint, week_receive_cents bigint,
  pending_approval_count bigint
)
language sql stable set search_path = '' as $$
  with t as (select app.org_today(p_org) as today)
  select
    coalesce(sum(amount_cents) filter (where kind = 'pagar' and due_date < t.today), 0)::bigint,
    count(*) filter (where kind = 'pagar' and due_date < t.today),
    coalesce(sum(amount_cents) filter (where kind = 'pagar' and due_date between t.today and t.today + 7), 0)::bigint,
    count(*) filter (where kind = 'pagar' and due_date between t.today and t.today + 7),
    coalesce(sum(amount_cents) filter (where kind = 'receber' and due_date < t.today), 0)::bigint,
    coalesce(sum(amount_cents) filter (where kind = 'receber' and due_date between t.today and t.today + 7), 0)::bigint,
    count(*) filter (where approval_status = 'pendente')
  from public.bills, t
  where organization_id = p_org and status = 'aberta'
$$;

-- ---------------------------------------------------------------- orçamento
-- Valor orçado por categoria principal e mês.
create table public.budgets (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  category_id uuid not null,
  month date not null check (extract(day from month) = 1),
  amount_cents bigint not null check (amount_cents > 0),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) default auth.uid(),
  unique (organization_id, category_id, month),
  foreign key (organization_id, category_id) references public.categories (organization_id, id)
);
alter table public.budgets enable row level security;
create policy budgets_select on public.budgets for select to authenticated using (app.is_member(organization_id));
create trigger audit_budgets after insert or update or delete on public.budgets
  for each row execute function app.audit();

-- Define o mesmo valor mensal de p_from_month a dezembro do ano (0 apaga).
create function public.set_budget(p_org uuid, p_category uuid, p_year integer, p_monthly_cents bigint, p_from_month integer default 1)
returns void
language plpgsql security definer set search_path = '' as $$
declare v_parent uuid; v_found boolean; m integer;
begin
  perform app.require(p_org, app.roles_manage());
  select true, c.parent_id into v_found, v_parent from public.categories c where c.id = p_category and c.organization_id = p_org;
  if not coalesce(v_found, false) then raise exception 'Categoria não encontrada.'; end if;
  if v_parent is not null then raise exception 'O orçamento é feito pela categoria principal (as subcategorias somam nela).'; end if;
  if p_year not between 2000 and 2100 or p_from_month not between 1 and 12 then raise exception 'Período inválido.'; end if;
  if p_monthly_cents is null or p_monthly_cents < 0 then raise exception 'O valor não pode ser negativo.'; end if;
  for m in p_from_month .. 12 loop
    if p_monthly_cents = 0 then
      delete from public.budgets where organization_id = p_org and category_id = p_category and month = make_date(p_year, m, 1);
    else
      insert into public.budgets (organization_id, category_id, month, amount_cents)
      values (p_org, p_category, make_date(p_year, m, 1), p_monthly_cents)
      on conflict (organization_id, category_id, month)
      do update set amount_cents = excluded.amount_cents, updated_at = now(), updated_by = auth.uid();
    end if;
  end loop;
end $$;

-- Orçado x realizado por categoria principal (regime de competência).
create function public.budget_vs_actual(p_org uuid, p_start date, p_end date)
returns table (category_id uuid, category_name text, kind public.category_kind, budget_cents bigint, actual_cents bigint)
language sql stable set search_path = '' as $$
  with actual as (
    select category_id, total_cents, 'receita'::public.category_kind as kind
    from public.report_by_category(p_org, p_start, p_end, 'receita', 'competencia')
    union all
    select category_id, total_cents, 'despesa'::public.category_kind
    from public.report_by_category(p_org, p_start, p_end, 'despesa', 'competencia')
  ), budget as (
    select b.category_id, sum(b.amount_cents)::bigint as total_cents
    from public.budgets b
    where b.organization_id = p_org and b.month between date_trunc('month', p_start)::date and p_end
    group by b.category_id
  )
  select c.id, c.name, c.kind, coalesce(b.total_cents, 0)::bigint, coalesce(a.total_cents, 0)::bigint
  from public.categories c
  left join budget b on b.category_id = c.id
  left join actual a on a.category_id = c.id
  where c.organization_id = p_org and c.parent_id is null and (b.total_cents is not null or a.total_cents is not null)
  order by c.kind desc, coalesce(b.total_cents, 0) desc, c.name
$$;

-- ---------------------------------------------------------------- fechamento
-- O que falta conferir antes de fechar o mês. Só contagens: nada de nomes de quem pagou.
create function public.period_checklist(p_org uuid, p_month date)
returns table (item text, pending bigint, blocking boolean)
language plpgsql stable security definer set search_path = '' as $$
declare v_start date := date_trunc('month', p_month)::date; v_end date;
begin
  if not app.is_member(p_org) then raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501'; end if;
  v_end := (v_start + interval '1 month - 1 day')::date;
  return query
    select 'caixas_abertos', count(*), true from public.cash_sessions s
      where s.organization_id = p_org and s.status = 'aberto' and s.opened_at < (v_end + 1)
    union all
    select 'extrato_pendente', count(*), false from public.statement_lines l
      where l.organization_id = p_org and l.status = 'pendente' and l.posted_date between v_start and v_end
    union all
    select 'contas_em_aberto', count(*), false from public.bills b
      where b.organization_id = p_org and b.status = 'aberta' and b.due_date between v_start and v_end
    union all
    select 'aguardando_aprovacao', count(*), false from public.bills b
      where b.organization_id = p_org and b.status = 'aberta' and b.approval_status = 'pendente' and b.due_date <= v_end
    union all
    select 'transferencias_em_transito', count(*), false from public.journal_entries e
      where e.organization_id = p_org and e.status = 'confirmado' and e.kind = 'transferencia'
        and e.counterpart_account_id is not null and e.cash_date <= v_end
        and not exists (select 1 from public.journal_entries r where r.transfer_group_id = e.transfer_group_id and r.id <> e.id
                        and r.kind = 'transferencia' and r.status = 'confirmado');
end $$;

-- ---------------------------------------------------------------- permissões
revoke all on public.bills, public.budgets from anon;
revoke insert, update, delete on public.bills, public.budgets from authenticated;
grant select on public.bills, public.budgets to authenticated;
grant execute on function app.roles_approve() to authenticated;
grant execute on function app.bill_needs_approval(uuid, text, bigint) to authenticated;
do $$
declare f text;
begin
  foreach f in array array[
    'create_bill(uuid, text, text, bigint, date, uuid, date, uuid, uuid, uuid, uuid, uuid, uuid, text, text, integer)',
    'update_bill(uuid, text, bigint, date)',
    'decide_bill(uuid, boolean, text)',
    'pay_bill(uuid, uuid, date, bigint, bigint, uuid)',
    'cancel_bill(uuid, text, boolean)',
    'bills_summary(uuid)',
    'set_budget(uuid, uuid, integer, bigint, integer)',
    'budget_vs_actual(uuid, date, date)',
    'period_checklist(uuid, date)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ====================================================================
-- migrations/20261026001100_uma_igreja.sql
-- ====================================================================
-- O Financeiro Proclamai é de uma igreja só.
-- Depois do primeiro cadastro, ninguém cria outra organização: novas pessoas entram pelo cadastro
-- que o administrador faz em Configurações (convite aceito no primeiro login).
-- app.multi_org = 'on' só existe para os testes automáticos (que simulam várias igrejas); a API não consegue definir isso.
create or replace function public.create_organization(p_name text, p_timezone text default 'America/Recife', p_document text default null)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  if auth.uid() is null then
    raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000';
  end if;
  if exists (select 1 from public.memberships where user_id = auth.uid() and is_active) then
    raise exception 'Você já participa de uma organização.' using errcode = '42501';
  end if;
  -- Trava para dois primeiros cadastros ao mesmo tempo.
  perform pg_advisory_xact_lock(hashtext('create_organization'));
  if coalesce(current_setting('app.multi_org', true), '') <> 'on' and exists (select 1 from public.organizations) then
    raise exception 'A igreja já está cadastrada. Peça ao administrador para liberar seu acesso em Configurações.' using errcode = '42501';
  end if;
  insert into public.organizations (name, timezone, document, created_by)
  values (trim(p_name), coalesce(p_timezone, 'America/Recife'), nullif(regexp_replace(coalesce(p_document, ''), '\D', '', 'g'), ''), auth.uid())
  returning id into v_org;
  insert into public.memberships (organization_id, user_id, role, created_by)
  values (v_org, auth.uid(), 'admin', auth.uid());
  perform app.seed_organization(v_org);
  return v_org;
end $$;

-- ====================================================================
-- migrations/20261227001200_proclamai360_base.sql
-- ====================================================================
-- Proclamai360 · Etapa 1: pessoas, setores, arcas e acessos por nível.
-- O financeiro continua com os perfis dele (tabela memberships). Quem lidera setor ou arca NÃO entra em
-- memberships: ganha um acesso em access_grants, ligado ao que cuida, e por isso não enxerga nada do financeiro.
-- O administrador é o mesmo dos dois lados (memberships.role = 'admin').

-- ---------------------------------------------------------------- pessoas
create table public.people (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  user_id uuid references auth.users (id) on delete set null, -- quando a pessoa também tem login
  full_name text not null check (length(trim(full_name)) between 2 and 120),
  phone text check (phone ~ '^\d{10,13}$'),                  -- só números, com DDD
  email text check (email = lower(email) and email like '%_@_%'),
  birth_date date check (birth_date > '1900-01-01'),
  kind text not null default 'membro' check (kind in ('membro', 'congregado', 'visitante')),
  guardian_name text,
  guardian_phone text check (guardian_phone ~ '^\d{10,13}$'),
  consent_on date,                                           -- quando a pessoa (ou o responsável) autorizou o cadastro
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (organization_id, id),
  unique (organization_id, user_id)
);
create index people_name_idx on public.people (organization_id, lower(full_name));

-- ---------------------------------------------------------------- setores e arcas
create table public.sectors (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null check (length(trim(name)) between 2 and 80),
  description text,
  ministry_id uuid, -- liga o setor ao ministério usado nos lançamentos do financeiro
  sort integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, slug),
  foreign key (organization_id, ministry_id) references public.ministries (organization_id, id)
);

create table public.arks (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null check (length(trim(name)) between 2 and 80),
  color text not null default '#6e0d1d' check (color ~ '^#[0-9a-f]{6}$'),
  address text check (length(address) <= 200),
  complement text check (length(complement) <= 120),
  weekday smallint check (weekday between 0 and 6),          -- 0 = domingo
  starts_at time,
  for_leaders boolean not null default false,                -- arca dos líderes de arca
  sort integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, slug)
);

create table public.sector_people (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  sector_id uuid not null,
  person_id uuid not null,
  created_at timestamptz not null default now(),
  unique (sector_id, person_id),
  foreign key (organization_id, sector_id) references public.sectors (organization_id, id) on delete cascade,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade
);
create index sector_people_person_idx on public.sector_people (person_id);

create table public.ark_people (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  ark_id uuid not null,
  person_id uuid not null,
  created_at timestamptz not null default now(),
  unique (ark_id, person_id),
  foreign key (organization_id, ark_id) references public.arks (organization_id, id) on delete cascade,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade
);
create index ark_people_person_idx on public.ark_people (person_id);

-- ---------------------------------------------------------------- acessos por nível
-- Uma pessoa pode ter vários: liderar uma arca e também um setor, por exemplo.
create table public.access_grants (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  user_id uuid not null references auth.users (id) on delete cascade,
  person_id uuid not null,
  level text not null check (level in ('supervisor_arcas', 'lider_arca', 'lider_setor')),
  sector_id uuid,
  ark_id uuid,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  revoked_at timestamptz,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade,
  foreign key (organization_id, sector_id) references public.sectors (organization_id, id),
  foreign key (organization_id, ark_id) references public.arks (organization_id, id),
  constraint access_grants_scope check (
    (level = 'lider_setor' and sector_id is not null and ark_id is null)
    or (level = 'lider_arca' and ark_id is not null and sector_id is null)
    or (level = 'supervisor_arcas' and ark_id is null and sector_id is null)
  )
);
create unique index access_grants_open_unique on public.access_grants
  (user_id, level, coalesce(sector_id, ark_id, organization_id)) where revoked_at is null;

-- ---------------------------------------------------------------- autorização
create function app.is_admin(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.can(p_org, array['admin']::public.member_role[])
$$;

-- Tem qualquer acesso ativo: financeiro ou liderança.
create function app.in_church(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.is_member(p_org) or exists (
    select 1 from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null)
$$;

create function app.leads_sector(p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.sectors s where s.id = p_sector and (
      app.is_admin(s.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and g.sector_id = s.id)))
$$;

create function app.leads_ark(p_ark uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.arks a where a.id = p_ark and (
      app.is_admin(a.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.organization_id = a.organization_id
          and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = a.id)))))
$$;

-- Pessoas que quem está logado pode ver: a si mesmo, as da sua arca e as do seu setor.
create function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
  union
  select sp.person_id from public.sector_people sp
    join public.access_grants g on g.sector_id = sp.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor'
  union
  select ap.person_id from public.ark_people ap
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
$$;

-- ---------------------------------------------------------------- auditoria
-- Do cadastro de pessoas, a auditoria guarda só o que mudou de situação, nunca os dados pessoais.
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    else p_row
  end
$$;

create trigger audit_people after insert or update or delete on public.people for each row execute function app.audit();
create trigger audit_sectors after insert or update or delete on public.sectors for each row execute function app.audit();
create trigger audit_arks after insert or update or delete on public.arks for each row execute function app.audit();
create trigger audit_sector_people after insert or update or delete on public.sector_people for each row execute function app.audit();
create trigger audit_ark_people after insert or update or delete on public.ark_people for each row execute function app.audit();
create trigger audit_access_grants after insert or update or delete on public.access_grants for each row execute function app.audit();

-- Tesoureiro e auditor veem o histórico do financeiro. O da gestão de pessoas é só do administrador.
drop policy audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated
  using (
    app.is_admin(organization_id)
    or (app.can(organization_id, app.roles_sensitive_read())
        and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants'))
  );

-- ---------------------------------------------------------------- RLS
alter table public.people enable row level security;
alter table public.sectors enable row level security;
alter table public.arks enable row level security;
alter table public.sector_people enable row level security;
alter table public.ark_people enable row level security;
alter table public.access_grants enable row level security;

create policy organizations_select_gestao on public.organizations for select to authenticated using (app.in_church(id));
create policy profiles_select_gestao on public.profiles for select to authenticated
  using (exists (select 1 from public.access_grants g where g.user_id = profiles.id and app.is_admin(g.organization_id)));

create policy people_select on public.people for select to authenticated
  using (app.is_admin(organization_id) or id in (select app.visible_people()));
create policy people_delete on public.people for delete to authenticated
  using (app.is_admin(organization_id) and user_id is null);

-- Nomes de setores e arcas são públicos dentro da igreja (estão no site).
create policy sectors_select on public.sectors for select to authenticated using (app.in_church(organization_id));
create policy sectors_update on public.sectors for update to authenticated
  using (app.is_admin(organization_id)) with check (app.is_admin(organization_id));
create policy arks_select on public.arks for select to authenticated using (app.in_church(organization_id));

create policy sector_people_select on public.sector_people for select to authenticated using (app.leads_sector(sector_id));
create policy sector_people_delete on public.sector_people for delete to authenticated using (app.leads_sector(sector_id));
create policy ark_people_select on public.ark_people for select to authenticated using (app.leads_ark(ark_id));
create policy ark_people_delete on public.ark_people for delete to authenticated using (app.leads_ark(ark_id));

create policy access_grants_select on public.access_grants for select to authenticated
  using (user_id = auth.uid() or app.is_admin(organization_id));

-- ---------------------------------------------------------------- funções da API
-- Quem lidera precisa achar alguém que já está cadastrado. Devolve só nome e final do telefone.
create function public.find_people(p_org uuid, p_query text)
returns table (id uuid, full_name text, phone_end text)
language plpgsql stable security definer set search_path = '' as $$
declare v_q text := replace(replace(replace(trim(p_query), '\', ''), '%', ''), '_', '');
begin
  if not (app.is_admin(p_org) or exists (
    select 1 from public.access_grants g where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null)) then
    raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501';
  end if;
  if length(v_q) < 3 then return; end if;
  return query
    select p.id, p.full_name, right(p.phone, 4) from public.people p
    where p.organization_id = p_org and p.is_active and p.full_name ilike '%' || v_q || '%'
    order by p.full_name limit 8;
end $$;

-- Coloca alguém no setor ou na arca. Só quem cuida dali.
create function public.add_to_group(p_person uuid, p_sector uuid default null, p_ark uuid default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.people where id = p_person;
  if v_org is null then raise exception 'Pessoa não encontrada.'; end if;
  if p_sector is not null and app.leads_sector(p_sector) then
    insert into public.sector_people (organization_id, sector_id, person_id) values (v_org, p_sector, p_person) on conflict do nothing;
  elsif p_ark is not null and app.leads_ark(p_ark) then
    insert into public.ark_people (organization_id, ark_id, person_id) values (v_org, p_ark, p_person) on conflict do nothing;
  else
    raise exception 'Você não cuida deste setor ou desta arca.' using errcode = '42501';
  end if;
end $$;

-- Cadastra ou altera uma pessoa. O líder só cadastra dentro do que cuida e só altera quem está ali.
create function public.save_person(
  p_org uuid, p_id uuid, p_name text, p_phone text, p_email text, p_birth date, p_kind text,
  p_guardian_name text, p_guardian_phone text, p_consent boolean, p_active boolean default true,
  p_sector uuid default null, p_ark uuid default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := p_id;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
  v_gphone text := nullif(regexp_replace(coalesce(p_guardian_phone, ''), '\D', '', 'g'), '');
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_gname text := nullif(trim(coalesce(p_guardian_name, '')), '');
  v_today date := app.org_today(p_org);
begin
  if auth.uid() is null then raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000'; end if;
  if p_birth > v_today then raise exception 'A data de nascimento está no futuro.'; end if;
  if p_birth > v_today - interval '12 years' and (v_gname is null or v_gphone is null) then
    raise exception 'Para cadastrar uma criança, informe o nome e o telefone do responsável.';
  end if;

  if v_id is null then
    if not (app.is_admin(p_org)
        or (p_sector is not null and app.leads_sector(p_sector) and exists (select 1 from public.sectors where id = p_sector and organization_id = p_org))
        or (p_ark is not null and app.leads_ark(p_ark) and exists (select 1 from public.arks where id = p_ark and organization_id = p_org))) then
      raise exception 'Você não cuida deste setor ou desta arca.' using errcode = '42501';
    end if;
    if not coalesce(p_consent, false) then
      raise exception 'Confirme que a pessoa autorizou o cadastro.';
    end if;
    insert into public.people (organization_id, full_name, phone, email, birth_date, kind, guardian_name, guardian_phone, consent_on, created_by)
    values (p_org, trim(p_name), v_phone, v_email, p_birth, p_kind, v_gname, v_gphone, v_today, auth.uid())
    returning id into v_id;
    if p_sector is not null or p_ark is not null then perform public.add_to_group(v_id, p_sector, p_ark); end if;
  else
    update public.people set full_name = trim(p_name), phone = v_phone, email = v_email, birth_date = p_birth, kind = p_kind,
      guardian_name = v_gname, guardian_phone = v_gphone,
      is_active = case when app.is_admin(p_org) then coalesce(p_active, true) else is_active end
    where id = v_id and organization_id = p_org and (app.is_admin(p_org) or id in (select app.visible_people()));
    if not found then raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501'; end if;
  end if;
  return v_id;
end $$;

create function public.update_ark(p_ark uuid, p_address text, p_complement text, p_weekday smallint, p_starts_at time) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not app.leads_ark(p_ark) then raise exception 'Você não cuida desta arca.' using errcode = '42501'; end if;
  update public.arks set address = nullif(trim(p_address), ''), complement = nullif(trim(p_complement), ''), weekday = p_weekday, starts_at = p_starts_at
  where id = p_ark;
end $$;

-- Quem lidera cada setor e cada arca (nome visível para quem tem acesso ao sistema).
create function public.church_leaders(p_org uuid)
returns table (level text, sector_id uuid, ark_id uuid, person_id uuid, full_name text)
language sql stable security definer set search_path = '' as $$
  select g.level, g.sector_id, g.ark_id, g.person_id, p.full_name
  from public.access_grants g join public.people p on p.id = g.person_id
  where g.organization_id = p_org and g.revoked_at is null and app.in_church(p_org)
  order by p.full_name
$$;

-- Usada antes de criar um login: confere a permissão e diz se o e-mail já tem usuário.
create function public.user_for_access(p_org uuid, p_email text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  return (select u.id from auth.users u where lower(u.email) = lower(trim(p_email)));
end $$;

create function public.grant_access(p_org uuid, p_user uuid, p_name text, p_phone text, p_level text, p_sector uuid default null, p_ark uuid default null)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid; v_id uuid; v_email text;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  select lower(email) into v_email from auth.users where id = p_user;
  if v_email is null then raise exception 'Login não encontrado.'; end if;
  -- A mesma pessoa pode já estar no cadastro, com ou sem login.
  select id into v_person from public.people where organization_id = p_org and user_id = p_user;
  if v_person is null then
    select id into v_person from public.people where organization_id = p_org and user_id is null and email = v_email order by created_at limit 1;
  end if;
  if v_person is null then
    insert into public.people (organization_id, user_id, full_name, phone, email, consent_on, created_by)
    values (p_org, p_user, trim(p_name), v_phone, v_email, app.org_today(p_org), auth.uid()) returning id into v_person;
  else
    update public.people set user_id = p_user, phone = coalesce(v_phone, phone), is_active = true where id = v_person;
  end if;
  insert into public.access_grants (organization_id, user_id, person_id, level, sector_id, ark_id, created_by)
  values (p_org, p_user, v_person, p_level, p_sector, p_ark, auth.uid()) returning id into v_id;
  if p_level <> 'supervisor_arcas' then perform public.add_to_group(v_person, p_sector, p_ark); end if;
  return v_id;
end $$;

create function public.revoke_access(p_grant uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.access_grants where id = p_grant;
  if v_org is null then raise exception 'Acesso não encontrado.'; end if;
  perform app.require(v_org, array['admin']::public.member_role[]);
  update public.access_grants set revoked_at = now() where id = p_grant and revoked_at is null;
end $$;

-- ---------------------------------------------------------------- setores e arcas da Proclamai
create function app.seed_church(p_org uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.sectors (organization_id, slug, name, description, sort) values
    (p_org, 'semeai', 'Semeai', 'Evangelismo: Noite dos Corações, Igreja Sem Paredes e outras ações missionárias.', 1),
    (p_org, 'consolidacao', 'Consolidação', 'Acolhimento de visitantes e novos membros.', 2),
    (p_org, 'libertai', 'Cura e Libertai', 'Aconselhamento individual e em grupo.', 3),
    (p_org, 'midia', 'Promídia', 'Comunicação da igreja antes, durante e depois dos cultos.', 4),
    (p_org, 'teens', 'Teens', 'Atividades para os jovens.', 5),
    (p_org, 'proclamarte', 'Proclamarte', 'Dança e teatro.', 6),
    (p_org, 'diaconato', 'Diaconato', 'Organização interna e apoio nas atividades.', 7),
    (p_org, 'ensinai', 'Ensinai', 'Ensino bíblico e Rota Proclamai.', 8),
    (p_org, 'adorai', 'Adorai', 'Louvor e adoração.', 9),
    (p_org, 'clamai', 'Clamai', 'Encontros de oração.', 10),
    (p_org, 'amai', 'Amai', 'Atividades para as famílias.', 11),
    (p_org, 'kids', 'Kids', 'Acolhimento e ensino das crianças.', 12)
  on conflict do nothing;
  insert into public.arks (organization_id, slug, name, color, address, complement, for_leaders, sort) values
    (p_org, 'amando', 'Amando Com Excelência', '#5a14ea', 'Rua José Almérico de Almeida, 383, Macaxeira, Recife', 'Residencial Cidade Recife, apto 102, bl. T', false, 1),
    (p_org, 'comecos', 'Novos Começos', '#960018', 'Rua Israel, 10 A, Loteamento Agamenom, Igarassu', 'Residencial Edson Zille', false, 2),
    (p_org, 'pao', 'Pão e Vinho', '#6c0d38', 'Rua João Cavalcanti, 395, Cruz de Rebouças, Igarassu', null, false, 3),
    (p_org, 'sinai', 'Monte Sinai', '#b8501a', 'Rua Sabiá Una, 325, Loteamento Viana e Moura, Igarassu', null, false, 4),
    (p_org, 'arvore', 'Árvore da Vida', '#143c02', 'Rua Piedade, 29, Loteamento Agamenom, Igarassu', null, false, 5),
    (p_org, 'videira', 'Videira Viva', '#8a00b8', null, null, true, 6)
  on conflict do nothing;
$$;
create function app.seed_church_on_create() returns trigger
language plpgsql security definer set search_path = '' as $$
begin perform app.seed_church(new.id); return new; end $$;
create trigger organizations_seed_church after insert on public.organizations for each row execute function app.seed_church_on_create();
select app.seed_church(id) from public.organizations;

-- ---------------------------------------------------------------- permissões
revoke all on public.people, public.sectors, public.arks, public.sector_people, public.ark_people, public.access_grants from anon, authenticated;
grant select, delete on public.people, public.sector_people, public.ark_people to authenticated;
grant select on public.sectors, public.arks, public.access_grants to authenticated;
grant update (name, description, ministry_id, is_active) on public.sectors to authenticated;
revoke execute on all functions in schema app from public, anon;
grant execute on function app.is_admin(uuid), app.in_church(uuid), app.leads_sector(uuid), app.leads_ark(uuid), app.visible_people() to authenticated;
revoke execute on function app.seed_church(uuid), app.seed_church_on_create() from authenticated;
do $$
declare f text;
begin
  foreach f in array array[
    'find_people(uuid, text)',
    'add_to_group(uuid, uuid, uuid)',
    'save_person(uuid, uuid, text, text, text, date, text, text, text, boolean, boolean, uuid, uuid)',
    'update_ark(uuid, text, text, smallint, time)',
    'church_leaders(uuid)',
    'user_for_access(uuid, text)',
    'grant_access(uuid, uuid, text, text, text, uuid, uuid)',
    'revoke_access(uuid)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ====================================================================
-- migrations/20261228001300_proclamai360_escalas.sql
-- ====================================================================
-- Proclamai360 · Etapa 2: escalas.
-- O líder monta a escala do setor e manda um link para cada pessoa. Quem recebe confirma sem ter login:
-- o link leva um código só daquela escala, e as funções *_by_token devolvem apenas o que é daquela pessoa.

-- ---------------------------------------------------------------- tabelas
create table public.duty_roles (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  sector_id uuid not null,
  name text not null check (length(trim(name)) between 2 and 40),
  sort integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (sector_id, id),
  foreign key (organization_id, sector_id) references public.sectors (organization_id, id) on delete cascade
);
create unique index duty_roles_name_idx on public.duty_roles (sector_id, lower(name));

create table public.rosters (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  sector_id uuid not null,
  title text not null check (length(trim(title)) between 2 and 80),
  on_date date not null,
  starts_at time not null,
  notes text check (length(notes) <= 1000),
  songs jsonb not null default '[]' check (jsonb_typeof(songs) = 'array' and jsonb_array_length(songs) <= 30 and length(songs::text) <= 12000),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (sector_id, id),
  foreign key (organization_id, sector_id) references public.sectors (organization_id, id) on delete cascade
);
create index rosters_date_idx on public.rosters (organization_id, on_date);

create table public.roster_people (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  sector_id uuid not null,
  roster_id uuid not null,
  role_id uuid not null,
  person_id uuid not null,
  token uuid not null default gen_random_uuid() unique,
  status text not null default 'pendente' check (status in ('pendente', 'confirmado', 'recusado')),
  note text check (length(note) <= 200),
  sent_at timestamptz,
  answered_at timestamptz,
  created_at timestamptz not null default now(),
  unique (roster_id, role_id, person_id),
  -- a escala e a função são sempre do mesmo setor
  foreign key (sector_id, roster_id) references public.rosters (sector_id, id) on delete cascade,
  foreign key (sector_id, role_id) references public.duty_roles (sector_id, id),
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade
);
create index roster_people_person_idx on public.roster_people (person_id);

-- Dias em que a pessoa avisou que não pode servir.
create table public.people_unavailable (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  person_id uuid not null,
  on_date date not null,
  created_at timestamptz not null default now(),
  unique (person_id, on_date),
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade
);

-- ---------------------------------------------------------------- regras
-- Mudou o dia ou a hora: a confirmação antiga não vale mais.
create function app.roster_moved() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.roster_people set status = 'pendente', sent_at = null, answered_at = null, note = null where roster_id = new.id;
  return new;
end $$;
create trigger rosters_moved after update of on_date, starts_at on public.rosters for each row
  when (old.on_date is distinct from new.on_date or old.starts_at is distinct from new.starts_at) execute function app.roster_moved();

-- Saiu do setor: sai das próximas escalas. As que já passaram ficam como histórico.
create function app.left_sector() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.roster_people rp using public.rosters r
  where r.id = rp.roster_id and rp.person_id = old.person_id and rp.sector_id = old.sector_id and r.on_date >= app.org_today(old.organization_id);
  return old;
end $$;
create trigger sector_people_left after delete on public.sector_people for each row execute function app.left_sector();

-- ---------------------------------------------------------------- auditoria
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    else p_row
  end
$$;
create trigger audit_duty_roles after insert or update or delete on public.duty_roles for each row execute function app.audit();
create trigger audit_rosters after insert or update or delete on public.rosters for each row execute function app.audit();
create trigger audit_roster_people after insert or update or delete on public.roster_people for each row execute function app.audit();

drop policy audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated
  using (
    app.is_admin(organization_id)
    or (app.can(organization_id, app.roles_sensitive_read())
        and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people'))
  );

-- ---------------------------------------------------------------- RLS: tudo da escala é só de quem cuida do setor
alter table public.duty_roles enable row level security;
alter table public.rosters enable row level security;
alter table public.roster_people enable row level security;
alter table public.people_unavailable enable row level security;

create policy duty_roles_select on public.duty_roles for select to authenticated using (app.leads_sector(sector_id));
create policy duty_roles_insert on public.duty_roles for insert to authenticated with check (app.leads_sector(sector_id));
create policy duty_roles_update on public.duty_roles for update to authenticated using (app.leads_sector(sector_id)) with check (app.leads_sector(sector_id));
create policy rosters_select on public.rosters for select to authenticated using (app.leads_sector(sector_id));
create policy rosters_update on public.rosters for update to authenticated using (app.leads_sector(sector_id)) with check (app.leads_sector(sector_id));
create policy rosters_delete on public.rosters for delete to authenticated using (app.leads_sector(sector_id));
create policy roster_people_select on public.roster_people for select to authenticated using (app.leads_sector(sector_id));
create policy roster_people_update on public.roster_people for update to authenticated using (app.leads_sector(sector_id)) with check (app.leads_sector(sector_id));
create policy roster_people_delete on public.roster_people for delete to authenticated using (app.leads_sector(sector_id));

-- ---------------------------------------------------------------- funções da API: líder
-- Cria a escala. Com p_copy, repete a equipe de outra escala do setor, menos quem avisou que não pode no dia novo.
create function public.create_roster(p_sector uuid, p_title text, p_date date, p_time time, p_notes text, p_songs jsonb default '[]', p_copy uuid default null)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_id uuid;
begin
  if not app.leads_sector(p_sector) then raise exception 'Você não cuida deste setor.' using errcode = '42501'; end if;
  select organization_id into v_org from public.sectors where id = p_sector;
  if p_date < app.org_today(v_org) then raise exception 'Escolha uma data de hoje em diante.'; end if;
  insert into public.rosters (organization_id, sector_id, title, on_date, starts_at, notes, songs, created_by)
  values (v_org, p_sector, trim(p_title), p_date, p_time, nullif(trim(p_notes), ''), coalesce(p_songs, '[]'), auth.uid()) returning id into v_id;
  if p_copy is not null then
    insert into public.roster_people (organization_id, sector_id, roster_id, role_id, person_id)
    select v_org, p_sector, v_id, rp.role_id, rp.person_id
    from public.roster_people rp
    join public.duty_roles d on d.id = rp.role_id and d.is_active
    join public.people p on p.id = rp.person_id and p.is_active
    join public.sector_people sp on sp.person_id = rp.person_id and sp.sector_id = p_sector
    where rp.roster_id = p_copy and rp.sector_id = p_sector
      and not exists (select 1 from public.people_unavailable u where u.person_id = rp.person_id and u.on_date = p_date);
  end if;
  return v_id;
end $$;

create function public.assign_roster(p_roster uuid, p_role uuid, p_person uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v public.rosters; v_id uuid;
begin
  select * into v from public.rosters where id = p_roster;
  if v.id is null or not app.leads_sector(v.sector_id) then raise exception 'Você não cuida deste setor.' using errcode = '42501'; end if;
  if v.on_date < app.org_today(v.organization_id) then raise exception 'Esta escala já passou.'; end if;
  if not exists (select 1 from public.duty_roles where id = p_role and sector_id = v.sector_id and is_active) then
    raise exception 'Função não encontrada neste setor.';
  end if;
  if not exists (select 1 from public.sector_people sp join public.people p on p.id = sp.person_id and p.is_active
                 where sp.sector_id = v.sector_id and sp.person_id = p_person) then
    raise exception 'Esta pessoa não faz parte do setor.';
  end if;
  insert into public.roster_people (organization_id, sector_id, roster_id, role_id, person_id)
  values (v.organization_id, v.sector_id, v.id, p_role, p_person) on conflict (roster_id, role_id, person_id) do nothing returning id into v_id;
  return v_id;
end $$;

-- Avisos para o líder: quem do setor não pode no dia ou já serve em outra escala no mesmo dia.
create function public.roster_conflicts(p_roster uuid) returns table (person_id uuid, reason text)
language plpgsql stable security definer set search_path = '' as $$
declare v public.rosters;
begin
  select * into v from public.rosters where id = p_roster;
  if v.id is null or not app.leads_sector(v.sector_id) then return; end if;
  return query
    select u.person_id, 'avisou que não pode'::text from public.people_unavailable u
      join public.sector_people sp on sp.person_id = u.person_id and sp.sector_id = v.sector_id
      where u.on_date = v.on_date
    union all
    select distinct rp.person_id, 'já está em ' || s.name || ', ' || to_char(r.starts_at, 'HH24:MI')
      from public.rosters r
      join public.roster_people rp on rp.roster_id = r.id and rp.status <> 'recusado'
      join public.sectors s on s.id = r.sector_id
      join public.sector_people sp on sp.person_id = rp.person_id and sp.sector_id = v.sector_id
      where r.organization_id = v.organization_id and r.on_date = v.on_date and r.id <> v.id;
end $$;

-- ---------------------------------------------------------------- funções da API: quem recebe o link, sem login
create function public.roster_by_token(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'church', o.name, 'sector', s.name, 'title', r.title, 'date', r.on_date, 'time', to_char(r.starts_at, 'HH24:MI'),
    'role', d.name, 'notes', r.notes, 'songs', r.songs, 'first_name', split_part(p.full_name, ' ', 1),
    'status', rp.status, 'open', r.on_date >= app.org_today(r.organization_id), 'today', app.org_today(r.organization_id),
    'unavailable', coalesce((select jsonb_agg(u.on_date order by u.on_date) from public.people_unavailable u
                             where u.person_id = p.id and u.on_date >= app.org_today(r.organization_id)), '[]'))
  from public.roster_people rp
  join public.rosters r on r.id = rp.roster_id
  join public.duty_roles d on d.id = rp.role_id
  join public.sectors s on s.id = r.sector_id
  join public.organizations o on o.id = r.organization_id
  join public.people p on p.id = rp.person_id
  -- Trinta dias depois da data, o link deixa de abrir.
  where rp.token = p_token and r.on_date > app.org_today(r.organization_id) - 30
$$;

create function public.answer_roster(p_token uuid, p_can boolean, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.roster_people rp
  set status = case when p_can then 'confirmado' else 'recusado' end,
      note = case when p_can then null else nullif(left(trim(p_note), 200), '') end,
      answered_at = now()
  from public.rosters r
  where r.id = rp.roster_id and rp.token = p_token and r.on_date >= app.org_today(r.organization_id);
  if not found then raise exception 'Esta escala não está mais aberta para resposta.'; end if;
end $$;

create function public.set_unavailable(p_token uuid, p_date date, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_person uuid; v_today date;
begin
  select rp.organization_id, rp.person_id, app.org_today(rp.organization_id) into v_org, v_person, v_today
  from public.roster_people rp join public.rosters r on r.id = rp.roster_id
  where rp.token = p_token and r.on_date >= app.org_today(rp.organization_id);
  if v_person is null then raise exception 'Esta escala não está mais aberta para resposta.'; end if;
  if p_date is null or p_date < v_today or p_date > v_today + 365 then raise exception 'Escolha uma data nos próximos 12 meses.'; end if;
  if p_on then
    insert into public.people_unavailable (organization_id, person_id, on_date) values (v_org, v_person, p_date) on conflict do nothing;
  else
    delete from public.people_unavailable where person_id = v_person and on_date = p_date;
  end if;
end $$;

-- ---------------------------------------------------------------- funções iniciais de louvor e mídia (o líder muda como quiser)
create function app.seed_duty_roles(p_org uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.duty_roles (organization_id, sector_id, name, sort)
  select p_org, s.id, f.name, f.sort
  from (values
    ('adorai', 'Ministro de louvor', 1), ('adorai', 'Vocal', 2), ('adorai', 'Violão', 3), ('adorai', 'Guitarra', 4),
    ('adorai', 'Teclado', 5), ('adorai', 'Baixo', 6), ('adorai', 'Bateria', 7),
    ('midia', 'Projeção', 1), ('midia', 'Câmera', 2), ('midia', 'Som', 3), ('midia', 'Transmissão', 4), ('midia', 'Fotos', 5)
  ) f (slug, name, sort)
  join public.sectors s on s.organization_id = p_org and s.slug = f.slug
  on conflict do nothing;
$$;
create or replace function app.seed_church_on_create() returns trigger
language plpgsql security definer set search_path = '' as $$
begin perform app.seed_church(new.id); perform app.seed_duty_roles(new.id); return new; end $$;
select app.seed_duty_roles(id) from public.organizations;

-- ---------------------------------------------------------------- permissões
revoke all on public.duty_roles, public.rosters, public.roster_people, public.people_unavailable from anon, authenticated;
grant select, insert (organization_id, sector_id, name, sort), update (name, sort, is_active) on public.duty_roles to authenticated;
grant select, update (title, on_date, starts_at, notes, songs), delete on public.rosters to authenticated;
grant select, update (sent_at), delete on public.roster_people to authenticated;
revoke execute on function app.roster_moved(), app.left_sector(), app.seed_duty_roles(uuid) from public, anon, authenticated;
do $$
declare f text;
begin
  foreach f in array array[
    'create_roster(uuid, text, date, time, text, jsonb, uuid)', 'assign_roster(uuid, uuid, uuid)', 'roster_conflicts(uuid)',
    'roster_by_token(uuid)', 'answer_roster(uuid, boolean, text)', 'set_unavailable(uuid, date, boolean)'
  ] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
grant execute on function public.roster_by_token(uuid), public.answer_roster(uuid, boolean, text), public.set_unavailable(uuid, date, boolean) to anon;

-- ====================================================================
-- migrations/20261228001400_duas_etapas_para_todos.sql
-- ====================================================================
-- Verificação em duas etapas para todo mundo que entra no sistema, e não só administrador e tesoureiro.
-- Vale enquanto a igreja exigir (organizations.require_mfa). Antes do código, a pessoa só enxerga
-- o próprio acesso e o nome da igreja, que é o que a tela de entrada precisa para pedir a ativação.

create or replace function app.mfa_satisfied(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
    or not coalesce((select o.require_mfa from public.organizations o where o.id = p_org), true)
$$;

create or replace function app.leads_sector(p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.sectors s where s.id = p_sector and app.mfa_satisfied(s.organization_id) and (
      app.is_admin(s.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and g.sector_id = s.id)))
$$;

create or replace function app.leads_ark(p_ark uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.arks a where a.id = p_ark and app.mfa_satisfied(a.organization_id) and (
      app.is_admin(a.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.organization_id = a.organization_id
          and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = a.id)))))
$$;

create or replace function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
  union
  select sp.person_id from public.sector_people sp
    join public.access_grants g on g.sector_id = sp.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor'
      and app.mfa_satisfied(g.organization_id)
  union
  select ap.person_id from public.ark_people ap
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
      and app.mfa_satisfied(g.organization_id)
$$;

create or replace function public.find_people(p_org uuid, p_query text)
returns table (id uuid, full_name text, phone_end text)
language plpgsql stable security definer set search_path = '' as $$
declare v_q text := replace(replace(replace(trim(p_query), '\', ''), '%', ''), '_', '');
begin
  if not (app.is_admin(p_org) or (app.mfa_satisfied(p_org) and exists (
    select 1 from public.access_grants g where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null))) then
    raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501';
  end if;
  if length(v_q) < 3 then return; end if;
  return query
    select p.id, p.full_name, right(p.phone, 4) from public.people p
    where p.organization_id = p_org and p.is_active and p.full_name ilike '%' || v_q || '%'
    order by p.full_name limit 8;
end $$;

create or replace function public.church_leaders(p_org uuid)
returns table (level text, sector_id uuid, ark_id uuid, person_id uuid, full_name text)
language sql stable security definer set search_path = '' as $$
  select g.level, g.sector_id, g.ark_id, g.person_id, p.full_name
  from public.access_grants g join public.people p on p.id = g.person_id
  where g.organization_id = p_org and g.revoked_at is null and app.in_church(p_org) and app.mfa_satisfied(p_org)
  order by p.full_name
$$;

-- ====================================================================
-- migrations/20261228001500_duas_etapas_opcionais.sql
-- ====================================================================
-- Entrada com e-mail e senha. A verificação em duas etapas passa a ser opção de cada pessoa, em Minha conta.
-- Continua obrigatória só para o administrador, enquanto a igreja exigir (organizations.require_mfa).
-- Quem ativou sempre precisa do código: sem isso, ter o autenticador não protegeria nada.

create function app.has_authenticator() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified')
$$;

create or replace function app.mfa_satisfied(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
    or (not app.has_authenticator() and (
      app.current_role_in(p_org) is distinct from 'admin'
      or not coalesce((select o.require_mfa from public.organizations o where o.id = p_org), true)))
$$;

-- As telas perguntam isto antes de abrir: falta o código (ou a ativação) para quem está logado?
create function public.my_mfa_pending() returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' and (
    app.has_authenticator() or exists (
      select 1 from public.memberships m join public.organizations o on o.id = m.organization_id
      where m.user_id = auth.uid() and m.is_active and m.role = 'admin' and o.require_mfa))
$$;
revoke all on function public.my_mfa_pending() from public, anon;
grant execute on function public.my_mfa_pending() to authenticated;

-- Só duas pessoas administram o sistema. Para trocar, primeiro muda-se o perfil de uma delas.
create function app.limit_admins() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_admins int;
begin
  -- Uma troca de cada vez por igreja, para dois pedidos ao mesmo tempo não passarem do limite.
  perform 1 from public.organizations where id = new.organization_id for update;
  select count(*) into v_admins from public.memberships m
    where m.organization_id = new.organization_id and m.role = 'admin' and m.is_active
      and (tg_table_name <> 'memberships' or m.id <> new.id);
  if tg_table_name = 'invitations' then
    v_admins := v_admins + (select count(*) from public.invitations i
      where i.organization_id = new.organization_id and i.role = 'admin' and i.id <> new.id
        and i.accepted_at is null and i.revoked_at is null);
  end if;
  if v_admins >= 2 then
    raise exception 'A igreja já tem dois administradores. Para trocar, mude antes o perfil de um deles.' using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger memberships_limit_admins before insert or update of role, is_active on public.memberships
  for each row when (new.role = 'admin' and new.is_active) execute function app.limit_admins();
create trigger invitations_limit_admins before insert on public.invitations
  for each row when (new.role = 'admin') execute function app.limit_admins();
revoke execute on function app.has_authenticator(), app.limit_admins() from public, anon, authenticated;

-- ====================================================================
-- migrations/20261228001600_proclamai360_arcas.sql
-- ====================================================================
-- Proclamai360 · Etapa 3: arcas.
-- O líder registra o encontro pelo celular: quem veio, quem faltou e os visitantes. Cada um vê só a sua arca.

-- ---------------------------------------------------------------- tabelas
create table public.ark_meetings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  ark_id uuid not null,
  on_date date not null,
  topic text check (length(topic) <= 120),
  notes text check (length(notes) <= 1000),
  extra_visitors smallint not null default 0 check (extra_visitors between 0 and 200),  -- visitantes sem cadastro
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (ark_id, on_date),
  unique (ark_id, id),
  foreign key (organization_id, ark_id) references public.arks (organization_id, id) on delete cascade
);
create index ark_meetings_date_idx on public.ark_meetings (organization_id, on_date);

-- Uma linha por pessoa da lista daquele dia: guarda também quem faltou.
create table public.ark_attendance (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  ark_id uuid not null,
  meeting_id uuid not null,
  person_id uuid not null,
  present boolean not null,
  visitor boolean not null default false,                    -- era visitante naquele dia
  unique (meeting_id, person_id),
  foreign key (ark_id, meeting_id) references public.ark_meetings (ark_id, id) on delete cascade,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade
);
create index ark_attendance_person_idx on public.ark_attendance (person_id);

-- ---------------------------------------------------------------- auditoria
-- O recado do encontro pode trazer pedidos de oração: não vai para o histórico.
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    else p_row
  end
$$;
create trigger audit_ark_meetings after insert or update or delete on public.ark_meetings for each row execute function app.audit();

drop policy audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated
  using (
    app.is_admin(organization_id)
    or (app.can(organization_id, app.roles_sensitive_read())
        and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings'))
  );

-- ---------------------------------------------------------------- RLS: só quem cuida da arca
alter table public.ark_meetings enable row level security;
alter table public.ark_attendance enable row level security;
create policy ark_meetings_select on public.ark_meetings for select to authenticated using (app.leads_ark(ark_id));
create policy ark_meetings_delete on public.ark_meetings for delete to authenticated using (app.leads_ark(ark_id));
create policy ark_attendance_select on public.ark_attendance for select to authenticated using (app.leads_ark(ark_id));

-- ---------------------------------------------------------------- funções da API
-- Grava o encontro inteiro de uma vez. p_visitors: [{"name": "...", "phone": "..."}], cadastrados como visitantes da arca.
create function public.save_ark_meeting(
  p_ark uuid, p_id uuid, p_date date, p_topic text, p_notes text, p_extra integer,
  p_present uuid[], p_visitors jsonb default '[]', p_consent boolean default false
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid; v_id uuid := p_id; v_person uuid; v jsonb;
  v_present uuid[] := coalesce(p_present, '{}');
begin
  if not app.leads_ark(p_ark) then raise exception 'Você não cuida desta arca.' using errcode = '42501'; end if;
  select organization_id into v_org from public.arks where id = p_ark;
  if p_date is null then raise exception 'Escolha a data do encontro.'; end if;
  if p_date > app.org_today(v_org) then raise exception 'Este dia ainda não chegou. Registre o encontro depois que ele acontecer.'; end if;
  if exists (select 1 from public.ark_meetings where ark_id = p_ark and on_date = p_date and id is distinct from p_id) then
    raise exception 'Esta arca já tem um encontro registrado neste dia. Abra-o na lista para alterar.';
  end if;
  if jsonb_typeof(coalesce(p_visitors, '[]')) <> 'array' or jsonb_array_length(coalesce(p_visitors, '[]')) > 20 then
    raise exception 'Cadastre até 20 visitantes por vez.';
  end if;

  if v_id is null then
    insert into public.ark_meetings (organization_id, ark_id, on_date, topic, notes, extra_visitors, created_by)
    values (v_org, p_ark, p_date, nullif(trim(p_topic), ''), nullif(trim(p_notes), ''), coalesce(p_extra, 0), auth.uid()) returning id into v_id;
    insert into public.ark_attendance (organization_id, ark_id, meeting_id, person_id, present, visitor)
    select v_org, p_ark, v_id, p.id, p.id = any(v_present), p.kind = 'visitante'
    from public.ark_people ap join public.people p on p.id = ap.person_id
    where ap.ark_id = p_ark and p.is_active;
  else
    update public.ark_meetings set on_date = p_date, topic = nullif(trim(p_topic), ''), notes = nullif(trim(p_notes), ''), extra_visitors = coalesce(p_extra, 0)
    where id = v_id and ark_id = p_ark;
    if not found then raise exception 'Encontro não encontrado.'; end if;
    update public.ark_attendance set present = person_id = any(v_present) where meeting_id = v_id;
    -- Quem entrou na arca depois só aparece no encontro antigo se esteve presente.
    insert into public.ark_attendance (organization_id, ark_id, meeting_id, person_id, present, visitor)
    select v_org, p_ark, v_id, p.id, true, p.kind = 'visitante'
    from public.ark_people ap join public.people p on p.id = ap.person_id
    where ap.ark_id = p_ark and p.id = any(v_present)
    on conflict (meeting_id, person_id) do nothing;
  end if;

  for v in select * from jsonb_array_elements(coalesce(p_visitors, '[]')) loop
    v_person := public.save_person(v_org, null, v ->> 'name', v ->> 'phone', null, null, 'visitante', null, null, p_consent, true, null, p_ark);
    insert into public.ark_attendance (organization_id, ark_id, meeting_id, person_id, present, visitor)
    values (v_org, p_ark, v_id, v_person, true, true);
  end loop;
  return v_id;
end $$;

-- Resumo dos encontros das arcas de quem está logado.
create function public.ark_meeting_summary(p_org uuid, p_since date, p_ark uuid default null)
returns table (id uuid, ark_id uuid, on_date date, topic text, present integer, visitors integer, listed integer)
language sql stable security definer set search_path = '' as $$
  select m.id, m.ark_id, m.on_date, m.topic,
    (count(a.id) filter (where a.present))::integer + m.extra_visitors,
    (count(a.id) filter (where a.present and a.visitor))::integer + m.extra_visitors,
    count(a.id)::integer
  from public.ark_meetings m left join public.ark_attendance a on a.meeting_id = m.id
  where m.organization_id = p_org and m.on_date >= p_since and (p_ark is null or m.ark_id = p_ark)
    and m.ark_id in (select k.id from public.arks k where k.organization_id = p_org and app.leads_ark(k.id))
  group by m.id
  order by m.on_date desc
$$;

-- ---------------------------------------------------------------- permissões
revoke all on public.ark_meetings, public.ark_attendance from anon, authenticated;
grant select, delete on public.ark_meetings to authenticated;
grant select on public.ark_attendance to authenticated;
revoke execute on function
  public.save_ark_meeting(uuid, uuid, date, text, text, integer, uuid[], jsonb, boolean),
  public.ark_meeting_summary(uuid, date, uuid) from public, anon;
grant execute on function
  public.save_ark_meeting(uuid, uuid, date, text, text, integer, uuid[], jsonb, boolean),
  public.ark_meeting_summary(uuid, date, uuid) to authenticated;

-- ====================================================================
-- migrations/20261228001700_proclamai360_lembretes_e_oracao.sql
-- ====================================================================
-- Proclamai360 · Arcas: pedidos de oração e lembretes no celular do líder.

-- ---------------------------------------------------------------- pedidos de oração
create table public.prayer_requests (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  ark_id uuid not null,
  person_id uuid,                                            -- vazio: pedido da arca inteira
  request text not null check (length(trim(request)) between 3 and 600),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  last_prayed_at timestamptz,
  answered_at timestamptz,
  foreign key (organization_id, ark_id) references public.arks (organization_id, id) on delete cascade,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade
);
create index prayer_requests_ark_idx on public.prayer_requests (ark_id, answered_at);

-- O texto do pedido é íntimo: não vai para o histórico.
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    else p_row
  end
$$;
create trigger audit_prayer_requests after insert or update or delete on public.prayer_requests for each row execute function app.audit();

drop policy audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated
  using (
    app.is_admin(organization_id)
    or (app.can(organization_id, app.roles_sensitive_read())
        and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests'))
  );

alter table public.prayer_requests enable row level security;
create policy prayer_requests_select on public.prayer_requests for select to authenticated using (app.leads_ark(ark_id));
create policy prayer_requests_delete on public.prayer_requests for delete to authenticated using (app.leads_ark(ark_id));

create function public.add_prayer_request(p_ark uuid, p_person uuid, p_request text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not app.leads_ark(p_ark) then raise exception 'Você não cuida desta arca.' using errcode = '42501'; end if;
  if length(trim(coalesce(p_request, ''))) not between 3 and 600 then raise exception 'Escreva o pedido, com até 600 letras.'; end if;
  if p_person is not null and not exists (select 1 from public.ark_people where ark_id = p_ark and person_id = p_person) then
    raise exception 'Esta pessoa não está na arca.';
  end if;
  insert into public.prayer_requests (organization_id, ark_id, person_id, request, created_by)
  select organization_id, id, p_person, trim(p_request), auth.uid() from public.arks where id = p_ark returning id into v_id;
  return v_id;
end $$;

-- p_step: 'orei', 'respondido' ou 'reabrir'.
create function public.update_prayer_request(p_id uuid, p_step text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.prayer_requests where id = p_id and app.leads_ark(ark_id)) then
    raise exception 'Você não cuida desta arca.' using errcode = '42501';
  end if;
  if p_step not in ('orei', 'respondido', 'reabrir') or p_step is null then raise exception 'Ação inválida.'; end if;
  update public.prayer_requests set
    last_prayed_at = case when p_step = 'orei' then now() else last_prayed_at end,
    answered_at = case p_step when 'respondido' then now() when 'reabrir' then null else answered_at end
  where id = p_id;
end $$;

-- ---------------------------------------------------------------- celulares que recebem lembretes
-- Só os serviços de aviso dos navegadores: o servidor nunca manda nada para outro endereço.
create table public.push_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  endpoint text not null unique check (
    length(endpoint) <= 1000
    and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/'
  ),
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{80,100}$'),
  auth text not null check (auth ~ '^[A-Za-z0-9_-]{16,40}$'),
  created_at timestamptz not null default now()
);
create index push_devices_user_idx on public.push_devices (user_id);
alter table public.push_devices enable row level security;

create function public.save_push_device(p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000'; end if;
  -- O mesmo celular passa a avisar quem entrou por último.
  insert into public.push_devices (user_id, endpoint, p256dh, auth) values (auth.uid(), p_endpoint, p_p256dh, p_auth)
  on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
  delete from public.push_devices where user_id = auth.uid()
    and id not in (select id from public.push_devices where user_id = auth.uid() order by created_at desc limit 10);
end $$;

create function public.remove_push_device(p_endpoint text) returns void
language sql security definer set search_path = '' as $$
  delete from public.push_devices where endpoint = p_endpoint and user_id = auth.uid()
$$;

-- Par de chaves que assina os avisos. O servidor cria na primeira vez e só ele lê.
create table public.push_keys (
  id boolean primary key default true check (id),
  public_key text not null,
  private_key text not null
);
alter table public.push_keys enable row level security;

create function public.push_key_pair(p_public text default null, p_private text default null)
returns table (public_key text, private_key text)
language plpgsql security definer set search_path = '' as $$
begin
  if p_public is not null and p_private is not null then
    insert into public.push_keys (public_key, private_key) values (p_public, p_private) on conflict (id) do nothing;
  end if;
  return query select k.public_key, k.private_key from public.push_keys k;
end $$;

create function public.push_devices_of(p_user uuid) returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select d.endpoint, d.p256dh, d.auth from public.push_devices d where d.user_id = p_user
$$;

create function public.drop_push_device(p_endpoint text) returns void
language sql security definer set search_path = '' as $$ delete from public.push_devices where endpoint = p_endpoint $$;

-- ---------------------------------------------------------------- lembretes das arcas
create table public.ark_reminders (
  ark_id uuid not null references public.arks (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('antes', 'depois')),
  on_date date not null,                                     -- dia do encontro
  sent_at timestamptz not null default now(),
  primary key (ark_id, user_id, kind, on_date)
);
alter table public.ark_reminders enable row level security;

-- Lembretes de hoje que ainda não saíram, uma linha por celular. Já marca como enviados: rodar de novo não repete.
-- 'antes' sai no dia do encontro (na véspera, se for de manhã); 'depois', no dia seguinte.
create function public.claim_ark_reminders()
returns table (endpoint text, p256dh text, auth text, kind text, ark_name text, ark_slug text, starts_at time, tomorrow boolean, visitors integer, prayers integer, registered boolean)
language sql volatile security definer set search_path = '' as $$
  with leaders as (
    select distinct k.id as ark_id, k.organization_id, k.weekday, coalesce(k.starts_at < '12:00', false) as morning, g.user_id, app.org_today(k.organization_id) as today
    from public.arks k join public.access_grants g on g.ark_id = k.id and g.level = 'lider_arca' and g.revoked_at is null
    where k.is_active and k.weekday is not null and exists (select 1 from public.push_devices d where d.user_id = g.user_id)
  ), moments as (
    select l.*, 'antes' as kind, l.today + l.morning::integer as on_date from leaders l
    union all
    select l.*, 'depois', l.today - 1 from leaders l
  ), due as (
    select m.*, mt.id as meeting_id,
      case m.kind
        when 'antes' then (select count(*) from public.ark_people ap join public.people p on p.id = ap.person_id where ap.ark_id = m.ark_id and p.kind = 'visitante' and p.is_active)
        else (select count(*) from public.ark_attendance a where a.meeting_id = mt.id and a.present and a.visitor)
      end::integer as visitors
    from moments m left join public.ark_meetings mt on mt.ark_id = m.ark_id and mt.on_date = m.on_date
    where extract(dow from m.on_date) = m.weekday
  ), claimed as (
    insert into public.ark_reminders (ark_id, user_id, kind, on_date)
    select d.ark_id, d.user_id, d.kind, d.on_date from due d
    where d.kind = 'antes' or d.meeting_id is null or d.visitors > 0
    on conflict do nothing
    returning ark_reminders.ark_id, ark_reminders.user_id, ark_reminders.kind
  )
  select v.endpoint, v.p256dh, v.auth, d.kind, k.name, k.slug, k.starts_at, d.on_date > d.today, d.visitors,
    (select count(*)::integer from public.prayer_requests r where r.ark_id = d.ark_id and r.answered_at is null),
    d.meeting_id is not null
  from claimed c join due d using (ark_id, user_id, kind)
  join public.arks k on k.id = d.ark_id
  join public.push_devices v on v.user_id = d.user_id
$$;

-- ---------------------------------------------------------------- permissões
revoke all on public.prayer_requests, public.push_devices, public.push_keys, public.ark_reminders from anon, authenticated;
grant select, delete on public.prayer_requests to authenticated;
revoke execute on function
  public.add_prayer_request(uuid, uuid, text), public.update_prayer_request(uuid, text),
  public.save_push_device(text, text, text), public.remove_push_device(text),
  public.push_key_pair(text, text), public.push_devices_of(uuid), public.drop_push_device(text), public.claim_ark_reminders()
  from public, anon, authenticated;
grant execute on function
  public.add_prayer_request(uuid, uuid, text), public.update_prayer_request(uuid, text),
  public.save_push_device(text, text, text), public.remove_push_device(text) to authenticated;
grant execute on function
  public.push_key_pair(text, text), public.push_devices_of(uuid), public.drop_push_device(text), public.claim_ark_reminders() to service_role;

-- ====================================================================
-- migrations/20261228001800_proclamai360_visitantes.sql
-- ====================================================================
-- Proclamai360 · Etapa 5: jornada do visitante.
-- Toda pessoa cadastrada como visitante entra na trilha: boas-vindas, conversa, arca. Cada passo tem prazo e alguém que cuida.
-- Quem organiza é o administrador e o líder da Consolidação; quem cuida de um visitante vê só os seus.

create table public.visitor_journeys (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  person_id uuid not null,
  source text not null check (source in ('qr', 'arca', 'cadastro')),
  step text not null default 'boas_vindas' check (step in ('boas_vindas', 'conversa', 'arca', 'integrado', 'encerrado')),
  due_on date,                                               -- até quando dar este passo
  owner_id uuid references auth.users (id) on delete set null, -- quem cuida
  ark_id uuid,
  wants_ark boolean not null default false,
  neighborhood text check (length(neighborhood) <= 80),
  how_found text check (how_found in ('convite', 'redes', 'passando', 'evento', 'outro')),
  prayer text check (length(prayer) <= 600),
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  unique (organization_id, id),
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade,
  foreign key (organization_id, ark_id) references public.arks (organization_id, id),
  constraint visitor_journeys_closed check ((step in ('integrado', 'encerrado')) = (closed_at is not null))
);
create unique index visitor_journeys_open_unique on public.visitor_journeys (person_id) where closed_at is null;
create index visitor_journeys_list_idx on public.visitor_journeys (organization_id, closed_at, due_on);

create table public.visitor_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  journey_id uuid not null,
  step text not null,
  note text check (length(note) <= 600),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  foreign key (organization_id, journey_id) references public.visitor_journeys (organization_id, id) on delete cascade
);
create index visitor_events_journey_idx on public.visitor_events (journey_id, created_at);

-- ---------------------------------------------------------------- autorização
create function app.manages_visitors(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.is_admin(p_org) or exists (
    select 1 from public.sectors s where s.organization_id = p_org and s.slug = 'consolidacao' and app.leads_sector(s.id))
$$;

create function app.follows_journey(p_org uuid, p_owner uuid, p_ark uuid, p_open boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  -- Sem responsável a comparação dá nulo; o coalesce garante que nulo seja "não".
  select coalesce(app.manages_visitors(p_org)
    or (p_open and p_owner = auth.uid() and app.in_church(p_org) and app.mfa_satisfied(p_org))
    or (p_open and p_ark is not null and app.leads_ark(p_ark)), false)
$$;

create or replace function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
  union
  select sp.person_id from public.sector_people sp
    join public.access_grants g on g.sector_id = sp.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor'
      and app.mfa_satisfied(g.organization_id)
  union
  select ap.person_id from public.ark_people ap
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
      and app.mfa_satisfied(g.organization_id)
  union
  select j.person_id from public.visitor_journeys j
    where app.follows_journey(j.organization_id, j.owner_id, j.ark_id, j.closed_at is null)
$$;

-- ---------------------------------------------------------------- a trilha
-- Prazo de cada passo, em dias a partir de hoje.
create function app.step_due(p_org uuid, p_step text) returns date
language sql stable security definer set search_path = '' as $$
  select app.org_today(p_org) + case p_step when 'boas_vindas' then 1 when 'conversa' then 7 when 'arca' then 21 end
$$;

-- Visitante novo entra na trilha sozinho. Se quem cadastrou lidera uma arca, é quem cuida.
create function app.start_journey() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_leads boolean;
begin
  if new.kind <> 'visitante' or not new.is_active then return null; end if;
  if exists (select 1 from public.visitor_journeys where person_id = new.id and closed_at is null) then return null; end if;
  v_leads := exists (select 1 from public.access_grants g
    where g.organization_id = new.organization_id and g.user_id = new.created_by and g.level = 'lider_arca' and g.revoked_at is null);
  insert into public.visitor_journeys (organization_id, person_id, source, due_on, owner_id)
  values (new.organization_id, new.id, case when new.created_by is null then 'qr' when v_leads then 'arca' else 'cadastro' end,
    app.step_due(new.organization_id, 'boas_vindas'), case when v_leads then new.created_by end)
  returning id into v_id;
  insert into public.visitor_events (organization_id, journey_id, step, created_by) values (new.organization_id, v_id, 'boas_vindas', new.created_by);
  return null;
end $$;
create trigger people_start_journey after insert on public.people for each row execute function app.start_journey();

-- Quem deixou de ser visitante no cadastro terminou a trilha; quem foi inativado também sai dela.
create function app.end_journey() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_step text := case when not new.is_active then 'encerrado' when new.kind <> 'visitante' then 'integrado' end; v public.visitor_journeys;
begin
  if v_step is null then return null; end if;
  update public.visitor_journeys set step = v_step, closed_at = now(), due_on = null
  where person_id = new.id and closed_at is null returning * into v;
  if v.id is not null then
    insert into public.visitor_events (organization_id, journey_id, step, created_by) values (v.organization_id, v.id, v_step, auth.uid());
  end if;
  return null;
end $$;
create trigger people_end_journey after update of kind, is_active on public.people for each row execute function app.end_journey();

create function app.journey_ark() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.visitor_journeys set ark_id = new.ark_id where person_id = new.person_id and closed_at is null and ark_id is null;
  return null;
end $$;
create trigger ark_people_journey after insert on public.ark_people for each row execute function app.journey_ark();

-- ---------------------------------------------------------------- auditoria
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    else p_row
  end
$$;
create trigger audit_visitor_journeys after insert or update or delete on public.visitor_journeys for each row execute function app.audit();

drop policy audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated
  using (
    app.is_admin(organization_id)
    or (app.can(organization_id, app.roles_sensitive_read())
        and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys'))
  );

-- ---------------------------------------------------------------- RLS
alter table public.visitor_journeys enable row level security;
alter table public.visitor_events enable row level security;
create policy visitor_journeys_select on public.visitor_journeys for select to authenticated
  using (app.follows_journey(organization_id, owner_id, ark_id, closed_at is null));
create policy visitor_events_select on public.visitor_events for select to authenticated
  using (exists (select 1 from public.visitor_journeys j where j.id = journey_id)); -- vale o RLS da jornada

-- ---------------------------------------------------------------- funções da API
-- Muda o passo e guarda a anotação. Sem passo, só anota. Voltar para um passo aberto reabre a jornada.
create function public.move_journey(p_id uuid, p_step text default null, p_note text default null) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.visitor_journeys; v_note text := nullif(trim(coalesce(p_note, '')), ''); v_closes boolean;
begin
  select * into v from public.visitor_journeys where id = p_id for update;
  if v.id is null or not app.follows_journey(v.organization_id, v.owner_id, v.ark_id, v.closed_at is null) then
    raise exception 'Você não cuida deste visitante.' using errcode = '42501';
  end if;
  if p_step is null and v_note is null then raise exception 'Escreva a anotação.'; end if;
  if p_step is not null and p_step not in ('boas_vindas', 'conversa', 'arca', 'integrado', 'encerrado') then raise exception 'Passo inválido.'; end if;
  if p_step is not null and p_step <> v.step then
    v_closes := p_step in ('integrado', 'encerrado');
    if not v_closes and v.closed_at is not null and exists (
      select 1 from public.visitor_journeys where person_id = v.person_id and closed_at is null) then
      raise exception 'Esta pessoa já tem outra jornada em andamento.';
    end if;
    update public.visitor_journeys set step = p_step, closed_at = case when v_closes then now() end, due_on = app.step_due(v.organization_id, p_step)
    where id = p_id;
    -- Quem ficou na igreja deixa de ser visitante no cadastro; reabrir volta a ser.
    if p_step = 'integrado' then update public.people set kind = 'congregado' where id = v.person_id and kind = 'visitante';
    elsif v.step = 'integrado' then update public.people set kind = 'visitante' where id = v.person_id and kind = 'congregado';
    end if;
  end if;
  insert into public.visitor_events (organization_id, journey_id, step, note, created_by)
  values (v.organization_id, p_id, coalesce(p_step, v.step), v_note, auth.uid());
end $$;

-- Quem pode cuidar de visitantes: administradores e líderes. `area` ajuda a escolher o líder da arca certa.
create function public.journey_owners(p_org uuid) returns table (user_id uuid, full_name text, area text)
language sql stable security definer set search_path = '' as $$
  select u.id, max(u.name), string_agg(distinct u.area, ', ') from (
    select g.user_id as id, p.full_name as name,
      case g.level when 'lider_arca' then 'arca ' || k.name when 'lider_setor' then s.name else 'supervisão de arcas' end as area
      from public.access_grants g join public.people p on p.id = g.person_id
      left join public.arks k on k.id = g.ark_id left join public.sectors s on s.id = g.sector_id
      where g.organization_id = p_org and g.revoked_at is null
    union all
    select m.user_id, pr.full_name, 'administração' from public.memberships m join public.profiles pr on pr.id = m.user_id
      where m.organization_id = p_org and m.is_active and m.role = 'admin'
  ) u where app.in_church(p_org) and app.mfa_satisfied(p_org) and u.name is not null
  group by u.id order by 2
$$;

create function public.assign_journey(p_id uuid, p_owner uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.visitor_journeys where id = p_id;
  if v_org is null or not app.manages_visitors(v_org) then
    raise exception 'Só o administrador e o líder da Consolidação escolhem quem cuida.' using errcode = '42501';
  end if;
  if p_owner is not null and not exists (select 1 from public.journey_owners(v_org) o where o.user_id = p_owner) then
    raise exception 'Escolha alguém que tenha acesso ao sistema.';
  end if;
  update public.visitor_journeys set owner_id = p_owner where id = p_id;
end $$;

-- Quantos entraram, ficaram e saíram desde uma data.
create function public.visitor_summary(p_org uuid, p_since date) returns table (entered integer, joined integer, ended integer)
language sql stable security definer set search_path = '' as $$
  select count(*)::integer, (count(*) filter (where step = 'integrado'))::integer, (count(*) filter (where step = 'encerrado'))::integer
  from public.visitor_journeys where organization_id = p_org and created_at >= p_since and app.manages_visitors(p_org)
$$;

-- Cadastro feito pela própria pessoa, sem login. Só o servidor chama. Nunca muda nem revela um cadastro que já existe.
create function public.register_visitor(p_name text, p_phone text, p_neighborhood text, p_how text, p_wants_ark boolean, p_prayer text, p_consent boolean)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid; v_person uuid; v_kind text; v_journey uuid;
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_phone text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if length(v_name) not between 2 and 120 then raise exception 'Escreva o seu nome.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Confira o WhatsApp, com o DDD.'; end if;
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para enviar o cadastro.'; end if;
  select id into v_org from public.organizations order by created_at limit 1;
  if v_org is null then raise exception 'Cadastro indisponível.'; end if;
  perform pg_advisory_xact_lock(hashtext('register_visitor'));
  if (select count(*) from public.visitor_journeys where organization_id = v_org and source = 'qr' and created_at > now() - interval '1 hour') >= 150 then
    raise exception 'Recebemos muitos cadastros agora. Tente de novo daqui a pouco.';
  end if;
  -- Mesmo telefone e mesmo primeiro nome: é a mesma pessoa. Famílias dividem o telefone, então só ele não basta.
  select id, kind into v_person, v_kind from public.people
  where organization_id = v_org and is_active and phone = v_phone
    and split_part(lower(full_name), ' ', 1) = split_part(lower(v_name), ' ', 1)
  order by created_at limit 1;
  if v_person is null then
    insert into public.people (organization_id, full_name, phone, kind, consent_on)
    values (v_org, v_name, v_phone, 'visitante', app.org_today(v_org)) returning id into v_person; -- o gatilho abre a jornada
  elsif v_kind <> 'visitante' or exists (select 1 from public.visitor_journeys where person_id = v_person and closed_at is null) then
    return false;
  else
    insert into public.visitor_journeys (organization_id, person_id, source, due_on) values (v_org, v_person, 'qr', app.step_due(v_org, 'boas_vindas'))
    returning id into v_journey;
    insert into public.visitor_events (organization_id, journey_id, step) values (v_org, v_journey, 'boas_vindas');
  end if;
  update public.visitor_journeys set neighborhood = nullif(trim(p_neighborhood), ''), how_found = nullif(p_how, ''),
    wants_ark = coalesce(p_wants_ark, false), prayer = nullif(trim(p_prayer), '')
  where person_id = v_person and closed_at is null;
  return true;
end $$;

-- ---------------------------------------------------------------- avisos no celular
-- Aparelhos de quem organiza os visitantes: administradores e líderes da Consolidação.
create function app.visitor_managers() returns table (organization_id uuid, user_id uuid)
language sql stable security definer set search_path = '' as $$
  select m.organization_id, m.user_id from public.memberships m where m.is_active and m.role = 'admin'
  union
  select g.organization_id, g.user_id from public.access_grants g join public.sectors s on s.id = g.sector_id
    where g.revoked_at is null and g.level = 'lider_setor' and s.slug = 'consolidacao'
$$;

create function public.visitor_manager_devices() returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select distinct d.endpoint, d.p256dh, d.auth from public.push_devices d join app.visitor_managers() m on m.user_id = d.user_id
$$;

create table public.visitor_reminders (
  user_id uuid not null references auth.users (id) on delete cascade,
  on_date date not null,
  primary key (user_id, on_date)
);
alter table public.visitor_reminders enable row level security;

-- Passos que vencem hoje ou já venceram: os meus e, para quem organiza, os que estão sem ninguém. Uma vez por dia.
create function public.claim_visitor_reminders() returns table (endpoint text, p256dh text, auth text, mine integer, unassigned integer)
language sql volatile security definer set search_path = '' as $$
  with late as (
    select j.organization_id, j.owner_id, app.org_today(j.organization_id) as today from public.visitor_journeys j
    where j.closed_at is null and j.due_on <= app.org_today(j.organization_id)
  ), counts as (
    select l.owner_id as user_id, l.today, 1 as mine, 0 as unassigned from late l
      where exists (select 1 from public.access_grants g where g.user_id = l.owner_id and g.organization_id = l.organization_id and g.revoked_at is null)
        or exists (select 1 from public.memberships m where m.user_id = l.owner_id and m.organization_id = l.organization_id and m.is_active and m.role = 'admin')
    union all
    select m.user_id, l.today, 0, 1 from late l join app.visitor_managers() m on m.organization_id = l.organization_id where l.owner_id is null
  ), due as (
    select c.user_id, max(c.today) as today, sum(c.mine)::integer as mine, sum(c.unassigned)::integer as unassigned from counts c
    where exists (select 1 from public.push_devices d where d.user_id = c.user_id) group by c.user_id
  ), claimed as (
    insert into public.visitor_reminders (user_id, on_date) select d.user_id, d.today from due d on conflict do nothing returning visitor_reminders.user_id
  )
  select v.endpoint, v.p256dh, v.auth, d.mine, d.unassigned
  from claimed c join due d using (user_id) join public.push_devices v on v.user_id = d.user_id
$$;

-- ---------------------------------------------------------------- quem já estava cadastrado como visitante
insert into public.visitor_journeys (organization_id, person_id, source, due_on)
select p.organization_id, p.id, 'cadastro', app.step_due(p.organization_id, 'conversa') from public.people p where p.kind = 'visitante' and p.is_active;
update public.visitor_journeys j set ark_id = (select ap.ark_id from public.ark_people ap where ap.person_id = j.person_id order by ap.created_at limit 1);

-- ---------------------------------------------------------------- permissões
revoke all on public.visitor_journeys, public.visitor_events, public.visitor_reminders from anon, authenticated;
grant select on public.visitor_journeys, public.visitor_events to authenticated;
revoke execute on function
  public.move_journey(uuid, text, text), public.assign_journey(uuid, uuid), public.journey_owners(uuid), public.visitor_summary(uuid, date),
  public.register_visitor(text, text, text, text, boolean, text, boolean), public.visitor_manager_devices(), public.claim_visitor_reminders()
  from public, anon, authenticated;
grant execute on function
  public.move_journey(uuid, text, text), public.assign_journey(uuid, uuid), public.journey_owners(uuid), public.visitor_summary(uuid, date) to authenticated;
grant execute on function
  public.register_visitor(text, text, text, text, boolean, text, boolean), public.visitor_manager_devices(), public.claim_visitor_reminders() to service_role;
revoke execute on function app.visitor_managers(), app.start_journey(), app.end_journey(), app.journey_ark(), app.step_due(uuid, text) from public, anon, authenticated;
grant execute on function app.manages_visitors(uuid), app.follows_journey(uuid, uuid, uuid, boolean) to authenticated;

-- ====================================================================
-- migrations/20261228001900_setor_libertai.sql
-- ====================================================================
-- O setor se chama Libertai (pedido da igreja em 28/12/2026).
update public.sectors set name = 'Libertai' where slug = 'libertai' and name = 'Cura e Libertai';

-- ====================================================================
-- migrations/20261228002000_lider_e_auxiliares.sql
-- ====================================================================
-- Proclamai360: cada setor e cada arca tem um líder e, se quiser, auxiliares.
-- O auxiliar vê e organiza o mesmo que o líder; muda só quem responde pela área.

alter table public.access_grants add column is_helper boolean not null default false;
alter table public.access_grants add constraint access_grants_helper check (not is_helper or level in ('lider_setor', 'lider_arca'));

-- Se já houver mais de um líder na mesma área, o mais antigo fica e os outros viram auxiliares.
update public.access_grants g set is_helper = true
where g.revoked_at is null and g.level <> 'supervisor_arcas' and exists (
  select 1 from public.access_grants o
  where o.revoked_at is null and o.level = g.level and coalesce(o.sector_id, o.ark_id) = coalesce(g.sector_id, g.ark_id)
    and (o.created_at, o.id) < (g.created_at, g.id));
create unique index access_grants_one_leader on public.access_grants (coalesce(sector_id, ark_id))
  where revoked_at is null and not is_helper and level <> 'supervisor_arcas';

drop function public.church_leaders(uuid);
create function public.church_leaders(p_org uuid)
returns table (level text, sector_id uuid, ark_id uuid, person_id uuid, full_name text, is_helper boolean)
language sql stable security definer set search_path = '' as $$
  select g.level, g.sector_id, g.ark_id, g.person_id, p.full_name, g.is_helper
  from public.access_grants g join public.people p on p.id = g.person_id
  where g.organization_id = p_org and g.revoked_at is null and app.in_church(p_org) and app.mfa_satisfied(p_org)
  order by g.is_helper, p.full_name
$$;

drop function public.grant_access(uuid, uuid, text, text, text, uuid, uuid);
create function public.grant_access(p_org uuid, p_user uuid, p_name text, p_phone text, p_level text, p_sector uuid default null, p_ark uuid default null, p_helper boolean default false)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid; v_id uuid; v_email text;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  select lower(email) into v_email from auth.users where id = p_user;
  if v_email is null then raise exception 'Login não encontrado.'; end if;
  if p_level <> 'supervisor_arcas' and not p_helper and exists (
    select 1 from public.access_grants g where g.organization_id = p_org and g.revoked_at is null and not g.is_helper
      and g.user_id <> p_user and g.level = p_level and coalesce(g.sector_id, g.ark_id) = coalesce(p_sector, p_ark)) then
    raise exception 'Já existe um líder aqui. Escolha Auxiliar ou use Tornar líder na lista de líderes.';
  end if;
  -- A mesma pessoa pode já estar no cadastro, com ou sem login.
  select id into v_person from public.people where organization_id = p_org and user_id = p_user;
  if v_person is null then
    select id into v_person from public.people where organization_id = p_org and user_id is null and email = v_email order by created_at limit 1;
  end if;
  if v_person is null then
    insert into public.people (organization_id, user_id, full_name, phone, email, consent_on, created_by)
    values (p_org, p_user, trim(p_name), v_phone, v_email, app.org_today(p_org), auth.uid()) returning id into v_person;
  else
    update public.people set user_id = p_user, phone = coalesce(v_phone, phone), is_active = true where id = v_person;
  end if;
  insert into public.access_grants (organization_id, user_id, person_id, level, sector_id, ark_id, is_helper, created_by)
  values (p_org, p_user, v_person, p_level, p_sector, p_ark, p_helper, auth.uid()) returning id into v_id;
  if p_level <> 'supervisor_arcas' then perform public.add_to_group(v_person, p_sector, p_ark); end if;
  return v_id;
end $$;

-- O auxiliar passa a ser o líder, e quem liderava continua como auxiliar.
create function public.make_leader(p_grant uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.access_grants;
begin
  select * into v from public.access_grants where id = p_grant and revoked_at is null;
  if v.id is null then raise exception 'Acesso não encontrado.'; end if;
  perform app.require(v.organization_id, array['admin']::public.member_role[]);
  if v.level = 'supervisor_arcas' then raise exception 'Este acesso não é de um setor nem de uma arca.'; end if;
  update public.access_grants set is_helper = true
  where revoked_at is null and not is_helper and id <> v.id and level = v.level and coalesce(sector_id, ark_id) = coalesce(v.sector_id, v.ark_id);
  update public.access_grants set is_helper = false where id = v.id;
end $$;

revoke execute on function
  public.church_leaders(uuid), public.grant_access(uuid, uuid, text, text, text, uuid, uuid, boolean), public.make_leader(uuid) from public, anon;
grant execute on function
  public.church_leaders(uuid), public.grant_access(uuid, uuid, text, text, text, uuid, uuid, boolean), public.make_leader(uuid) to authenticated;

-- ====================================================================
-- migrations/20261228002100_nivel_pastor.sql
-- ====================================================================
-- Proclamai360: nível Pastor. Cuida de todas as pessoas, arcas, setores e visitantes.
-- Não cria usuários nem vê o financeiro. Não há limite de pastores.

alter table public.access_grants drop constraint access_grants_level_check;
alter table public.access_grants add constraint access_grants_level_check
  check (level in ('pastor', 'supervisor_arcas', 'lider_arca', 'lider_setor'));
alter table public.access_grants drop constraint access_grants_scope;
alter table public.access_grants add constraint access_grants_scope check (
  (level = 'lider_setor' and sector_id is not null and ark_id is null)
  or (level = 'lider_arca' and ark_id is not null and sector_id is null)
  or (level in ('pastor', 'supervisor_arcas') and ark_id is null and sector_id is null)
);

-- Quem cuida da igreja inteira: administradores e pastores.
create function app.oversees(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.is_admin(p_org) or (app.mfa_satisfied(p_org) and exists (
    select 1 from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor'))
$$;
revoke execute on function app.oversees(uuid) from public, anon;
grant execute on function app.oversees(uuid) to authenticated;

create or replace function app.leads_sector(p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.sectors s where s.id = p_sector and app.mfa_satisfied(s.organization_id) and (
      app.oversees(s.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and g.sector_id = s.id)))
$$;

create or replace function app.leads_ark(p_ark uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.arks a where a.id = p_ark and app.mfa_satisfied(a.organization_id) and (
      app.oversees(a.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.organization_id = a.organization_id
          and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = a.id)))))
$$;

create or replace function app.manages_visitors(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.oversees(p_org) or exists (
    select 1 from public.sectors s where s.organization_id = p_org and s.slug = 'consolidacao' and app.leads_sector(s.id))
$$;

create or replace function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
  union
  select p.id from public.people p join public.access_grants g on g.organization_id = p.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor' and app.mfa_satisfied(g.organization_id)
  union
  select sp.person_id from public.sector_people sp
    join public.access_grants g on g.sector_id = sp.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor'
      and app.mfa_satisfied(g.organization_id)
  union
  select ap.person_id from public.ark_people ap
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
      and app.mfa_satisfied(g.organization_id)
  union
  select j.person_id from public.visitor_journeys j
    where app.follows_journey(j.organization_id, j.owner_id, j.ark_id, j.closed_at is null)
$$;

-- Só o administrador cria usuários; aqui muda apenas que Pastor, como Supervisor, não pertence a um grupo.
create or replace function public.grant_access(p_org uuid, p_user uuid, p_name text, p_phone text, p_level text, p_sector uuid default null, p_ark uuid default null, p_helper boolean default false)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid; v_id uuid; v_email text;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  select lower(email) into v_email from auth.users where id = p_user;
  if v_email is null then raise exception 'Login não encontrado.'; end if;
  if p_level in ('lider_setor', 'lider_arca') and not p_helper and exists (
    select 1 from public.access_grants g where g.organization_id = p_org and g.revoked_at is null and not g.is_helper
      and g.user_id <> p_user and g.level = p_level and coalesce(g.sector_id, g.ark_id) = coalesce(p_sector, p_ark)) then
    raise exception 'Já existe um líder aqui. Escolha Auxiliar ou use Tornar líder na lista de líderes.';
  end if;
  -- A mesma pessoa pode já estar no cadastro, com ou sem login.
  select id into v_person from public.people where organization_id = p_org and user_id = p_user;
  if v_person is null then
    select id into v_person from public.people where organization_id = p_org and user_id is null and email = v_email order by created_at limit 1;
  end if;
  if v_person is null then
    insert into public.people (organization_id, user_id, full_name, phone, email, consent_on, created_by)
    values (p_org, p_user, trim(p_name), v_phone, v_email, app.org_today(p_org), auth.uid()) returning id into v_person;
  else
    update public.people set user_id = p_user, phone = coalesce(v_phone, phone), is_active = true where id = v_person;
  end if;
  insert into public.access_grants (organization_id, user_id, person_id, level, sector_id, ark_id, is_helper, created_by)
  values (p_org, p_user, v_person, p_level, p_sector, p_ark, p_helper, auth.uid()) returning id into v_id;
  if p_level in ('lider_setor', 'lider_arca') then perform public.add_to_group(v_person, p_sector, p_ark); end if;
  return v_id;
end $$;

-- O pastor também cadastra pessoas sem escolher um grupo.
create or replace function public.save_person(
  p_org uuid, p_id uuid, p_name text, p_phone text, p_email text, p_birth date, p_kind text,
  p_guardian_name text, p_guardian_phone text, p_consent boolean, p_active boolean default true,
  p_sector uuid default null, p_ark uuid default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := p_id;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
  v_gphone text := nullif(regexp_replace(coalesce(p_guardian_phone, ''), '\D', '', 'g'), '');
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_gname text := nullif(trim(coalesce(p_guardian_name, '')), '');
  v_today date := app.org_today(p_org);
begin
  if auth.uid() is null then raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000'; end if;
  if p_birth > v_today then raise exception 'A data de nascimento está no futuro.'; end if;
  if p_birth > v_today - interval '12 years' and (v_gname is null or v_gphone is null) then
    raise exception 'Para cadastrar uma criança, informe o nome e o telefone do responsável.';
  end if;

  if v_id is null then
    if not (app.oversees(p_org)
        or (p_sector is not null and app.leads_sector(p_sector) and exists (select 1 from public.sectors where id = p_sector and organization_id = p_org))
        or (p_ark is not null and app.leads_ark(p_ark) and exists (select 1 from public.arks where id = p_ark and organization_id = p_org))) then
      raise exception 'Você não cuida deste setor ou desta arca.' using errcode = '42501';
    end if;
    if not coalesce(p_consent, false) then
      raise exception 'Confirme que a pessoa autorizou o cadastro.';
    end if;
    insert into public.people (organization_id, full_name, phone, email, birth_date, kind, guardian_name, guardian_phone, consent_on, created_by)
    values (p_org, trim(p_name), v_phone, v_email, p_birth, p_kind, v_gname, v_gphone, v_today, auth.uid())
    returning id into v_id;
    if p_sector is not null or p_ark is not null then perform public.add_to_group(v_id, p_sector, p_ark); end if;
  else
    update public.people set full_name = trim(p_name), phone = v_phone, email = v_email, birth_date = p_birth, kind = p_kind,
      guardian_name = v_gname, guardian_phone = v_gphone,
      is_active = case when app.is_admin(p_org) then coalesce(p_active, true) else is_active end
    where id = v_id and organization_id = p_org and (app.is_admin(p_org) or id in (select app.visible_people()));
    if not found then raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.journey_owners(p_org uuid) returns table (user_id uuid, full_name text, area text)
language sql stable security definer set search_path = '' as $$
  select u.id, max(u.name), string_agg(distinct u.area, ', ') from (
    select g.user_id as id, p.full_name as name,
      case g.level when 'pastor' then 'pastor' when 'lider_arca' then 'arca ' || k.name when 'lider_setor' then s.name else 'supervisão de arcas' end as area
      from public.access_grants g join public.people p on p.id = g.person_id
      left join public.arks k on k.id = g.ark_id left join public.sectors s on s.id = g.sector_id
      where g.organization_id = p_org and g.revoked_at is null
    union all
    select m.user_id, pr.full_name, 'administração' from public.memberships m join public.profiles pr on pr.id = m.user_id
      where m.organization_id = p_org and m.is_active and m.role = 'admin'
  ) u where app.in_church(p_org) and app.mfa_satisfied(p_org) and u.name is not null
  group by u.id order by 2
$$;

-- ====================================================================
-- migrations/20261228002200_encaminhamentos.sql
-- ====================================================================
-- Proclamai360: encaminhar uma pessoa para um setor.
-- Quem cuida da pessoa pede ajuda a um setor (aconselhamento, oração, ensino, voluntariado) e acompanha a resposta.
-- O setor vê a pessoa enquanto o pedido está aberto. No Libertai fica só a data e quem atendeu, nunca o assunto.

create table public.sector_referrals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  sector_id uuid not null,
  person_id uuid not null,
  status text not null default 'aberto' check (status in ('aberto', 'atendendo', 'concluido', 'cancelado')),
  note text check (length(note) <= 400),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  taken_at timestamptz,                                       -- quando o setor atendeu
  taken_by uuid references auth.users (id) on delete set null, -- e quem
  closed_at timestamptz,
  foreign key (organization_id, sector_id) references public.sectors (organization_id, id) on delete cascade,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade,
  constraint sector_referrals_closed check ((status in ('concluido', 'cancelado')) = (closed_at is not null))
);
create unique index sector_referrals_open_unique on public.sector_referrals (sector_id, person_id) where closed_at is null;
create index sector_referrals_person_idx on public.sector_referrals (person_id);

alter table public.sector_referrals enable row level security;
revoke all on public.sector_referrals from anon, authenticated;
grant select on public.sector_referrals to authenticated;
-- Vê quem cuida do setor e quem encaminhou.
create policy sector_referrals_select on public.sector_referrals for select to authenticated
  using (app.leads_sector(sector_id)
    or (created_by = auth.uid() and app.in_church(organization_id) and app.mfa_satisfied(organization_id)));

create or replace function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
  union
  select p.id from public.people p join public.access_grants g on g.organization_id = p.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor' and app.mfa_satisfied(g.organization_id)
  union
  select sp.person_id from public.sector_people sp
    join public.access_grants g on g.sector_id = sp.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor'
      and app.mfa_satisfied(g.organization_id)
  union
  select r.person_id from public.sector_referrals r
    join public.access_grants g on g.sector_id = r.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and r.closed_at is null
      and app.mfa_satisfied(g.organization_id)
  union
  select ap.person_id from public.ark_people ap
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
      and app.mfa_satisfied(g.organization_id)
  union
  select j.person_id from public.visitor_journeys j
    where app.follows_journey(j.organization_id, j.owner_id, j.ark_id, j.closed_at is null)
$$;

create function public.refer_person(p_sector uuid, p_person uuid, p_note text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; s public.sectors; v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  select * into s from public.sectors where id = p_sector and is_active;
  if s.id is null or not app.in_church(s.organization_id) or not app.mfa_satisfied(s.organization_id)
    or not exists (select 1 from public.people p where p.id = p_person and p.organization_id = s.organization_id and p.is_active
      and (app.is_admin(s.organization_id) or p.id in (select app.visible_people()))) then
    raise exception 'Você não cuida desta pessoa.' using errcode = '42501';
  end if;
  if length(v_note) > 400 then raise exception 'O recado passou de 400 letras.'; end if;
  if s.slug = 'libertai' and v_note is not null then
    raise exception 'No Libertai não se escreve o assunto. Converse direto com quem vai atender.';
  end if;
  if exists (select 1 from public.sector_referrals where sector_id = p_sector and person_id = p_person and closed_at is null) then
    raise exception 'Esta pessoa já foi encaminhada para este setor.';
  end if;
  insert into public.sector_referrals (organization_id, sector_id, person_id, note, created_by)
  values (s.organization_id, s.id, p_person, v_note, auth.uid()) returning id into v_id;
  return v_id;
end $$;

-- 'atendendo' e 'concluido': quem cuida do setor. 'cancelado': quem encaminhou, enquanto ninguém atendeu, ou o setor.
create function public.move_referral(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.sector_referrals; v_leads boolean;
begin
  select * into r from public.sector_referrals where id = p_id for update;
  v_leads := coalesce(app.leads_sector(r.sector_id), false);
  if r.id is null or not (v_leads or (p_status = 'cancelado' and r.status = 'aberto' and r.created_by = auth.uid()
      and app.in_church(r.organization_id) and app.mfa_satisfied(r.organization_id))) then
    raise exception 'Você não cuida deste setor.' using errcode = '42501';
  end if;
  if r.closed_at is not null then raise exception 'Este encaminhamento já foi encerrado.'; end if;
  if p_status is null or p_status not in ('atendendo', 'concluido', 'cancelado') then raise exception 'Situação inválida.'; end if;
  update public.sector_referrals set status = p_status,
    taken_at = case when p_status = 'cancelado' then taken_at else coalesce(taken_at, now()) end,
    taken_by = case when p_status = 'cancelado' then taken_by else coalesce(taken_by, auth.uid()) end,
    closed_at = case when p_status = 'atendendo' then null else now() end
  where id = p_id;
end $$;

-- Celulares de quem cuida do setor, para o servidor avisar que alguém chegou.
create function public.push_devices_of_sector(p_sector uuid) returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select distinct d.endpoint, d.p256dh, d.auth from public.push_devices d
  join public.access_grants g on g.user_id = d.user_id
  where g.sector_id = p_sector and g.level = 'lider_setor' and g.revoked_at is null
$$;

revoke execute on function public.refer_person(uuid, uuid, text), public.move_referral(uuid, text), public.push_devices_of_sector(uuid) from public, anon, authenticated;
grant execute on function public.refer_person(uuid, uuid, text), public.move_referral(uuid, text) to authenticated;
grant execute on function public.push_devices_of_sector(uuid) to service_role;

-- ---------------------------------------------------------------- auditoria
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    when p_table = 'sector_referrals' then p_row - 'note' - 'person_id'
    else p_row
  end
$$;
create trigger audit_sector_referrals after insert or update or delete on public.sector_referrals for each row execute function app.audit();
alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals'))
);

-- ====================================================================
-- migrations/20261228002300_extrato_de_qualquer_banco.sql
-- ====================================================================
-- Financeiro: extrato em CSV de qualquer banco e sugestão de categoria.

alter table public.statement_imports drop constraint statement_imports_source_check;
alter table public.statement_imports add constraint statement_imports_source_check
  check (source in ('mercado_pago_extrato', 'mercado_pago_liberacoes', 'ofx', 'mercado_pago_api', 'csv'));

-- Que categoria a igreja já deu a movimentos com este texto. Roda com o acesso de quem pergunta:
-- o texto do extrato traz nomes, e só quem concilia ou audita pode ler.
create function public.statement_category_history(p_org uuid)
returns table (description text, category_id uuid, uses bigint)
language sql stable set search_path = '' as $$
  select s.description, a.category_id, count(*)
  from public.statement_lines s
  join public.journal_lines l on l.entry_id = s.entry_id
  join public.ledger_accounts a on a.id = l.ledger_account_id
  join public.categories c on c.id = a.category_id
  where s.organization_id = p_org and s.status = 'conciliado' and s.description is not null
    -- A tarifa separada de um recebimento não é a escolha da pessoa.
    and c.kind = (case when s.net_cents > 0 then 'receita' else 'despesa' end)::public.category_kind
  group by 1, 2
  order by 3 desc
  limit 1000
$$;
revoke execute on function public.statement_category_history(uuid) from public, anon;
grant execute on function public.statement_category_history(uuid) to authenticated;

-- ====================================================================
-- migrations/20261228002400_eventos.sql
-- ====================================================================
-- Proclamai360: agenda e inscrição em eventos.
-- Administradores e pastores criam o evento. O setor responsável, quando houver, vê os inscritos e recebe na porta.
-- A pessoa se inscreve sem login e recebe um ingresso com QR code. Quem vem pela primeira vez entra na jornada do visitante ao chegar.

create table public.events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,70}$'),
  title text not null check (length(trim(title)) between 2 and 100),
  description text check (length(description) <= 3000),
  location text check (length(location) <= 160),
  starts_at timestamptz not null,
  ends_at timestamptz,
  sector_id uuid,                                            -- quem recebe na porta
  registration boolean not null default true,
  capacity integer check (capacity between 1 and 20000),     -- vazio: sem limite
  status text not null default 'rascunho' check (status in ('rascunho', 'publicado', 'cancelado')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (organization_id, id),
  unique (organization_id, slug),
  foreign key (organization_id, sector_id) references public.sectors (organization_id, id),
  constraint events_period check (ends_at > starts_at)
);
create index events_list_idx on public.events (organization_id, starts_at);

create table public.event_registrations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  event_id uuid not null,
  token uuid not null unique default gen_random_uuid(),      -- o ingresso
  full_name text not null check (length(full_name) between 2 and 120),
  phone text not null check (phone ~ '^\d{10,13}$'),
  people smallint not null default 1 check (people between 1 and 10), -- a pessoa e quem vem com ela
  first_visit boolean not null default false,
  created_at timestamptz not null default now(),             -- também é quando autorizou o uso dos dados
  checked_in_at timestamptz,
  checked_in_by uuid references auth.users (id) on delete set null,
  foreign key (organization_id, event_id) references public.events (organization_id, id) on delete cascade
);
create index event_registrations_event_idx on public.event_registrations (event_id, created_at);
create unique index event_registrations_same_person on public.event_registrations (event_id, phone, split_part(lower(full_name), ' ', 1));

-- ---------------------------------------------------------------- autorização
create function app.serves_event(p_org uuid, p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app.oversees(p_org) or (p_sector is not null and app.leads_sector(p_sector)), false)
$$;

alter table public.events enable row level security;
alter table public.event_registrations enable row level security;
revoke all on public.events, public.event_registrations from anon, authenticated;
grant select on public.events, public.event_registrations to authenticated;
create policy events_select on public.events for select to authenticated using (app.serves_event(organization_id, sector_id));
create policy event_registrations_select on public.event_registrations for select to authenticated
  using (exists (select 1 from public.events e where e.id = event_id)); -- vale o RLS do evento

-- ---------------------------------------------------------------- quem organiza
-- Cria (sem p_id) ou altera. O endereço do evento nasce do título e não muda depois, porque já pode ter sido enviado.
create function public.save_event(
  p_id uuid, p_org uuid, p_title text, p_description text, p_location text, p_date date, p_time time,
  p_end_date date, p_end_time time, p_sector uuid, p_registration boolean, p_capacity integer
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_org; v_tz text; v_start timestamptz; v_end timestamptz; v_base text; v_slug text; v_id uuid; v_taken integer; n integer := 1;
  v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then
    select organization_id into v_org from public.events where id = p_id for update;
  end if;
  if v_org is null or not app.oversees(v_org) then
    raise exception 'Só administradores e pastores organizam os eventos.' using errcode = '42501';
  end if;
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome do evento.'; end if;
  if p_date is null or p_time is null then raise exception 'Informe o dia e a hora.'; end if;
  if p_end_date is not null and p_end_time is null then raise exception 'Informe a hora em que termina.'; end if;
  select timezone into v_tz from public.organizations where id = v_org;
  v_start := (p_date + p_time) at time zone v_tz;
  if p_end_time is not null then
    -- Sem o dia do fim, é no mesmo dia; se a hora for menor, passou da meia-noite.
    v_end := (coalesce(p_end_date, p_date + case when p_end_time <= p_time then 1 else 0 end) + p_end_time) at time zone v_tz;
    if v_end <= v_start then raise exception 'O evento precisa terminar depois de começar.'; end if;
  end if;
  if p_id is not null then
    select coalesce(sum(people), 0) into v_taken from public.event_registrations where event_id = p_id;
    if p_capacity < v_taken then raise exception 'Já há % pessoas inscritas. As vagas não podem ser menos que isso.', v_taken; end if;
    update public.events set title = v_title, description = nullif(trim(p_description), ''), location = nullif(trim(p_location), ''),
      starts_at = v_start, ends_at = v_end, sector_id = p_sector, registration = coalesce(p_registration, false), capacity = p_capacity
    where id = p_id;
    return p_id;
  end if;
  v_base := trim(both '-' from left(regexp_replace(translate(lower(v_title), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+', '-', 'g'), 60));
  if length(v_base) < 2 then v_base := 'evento'; end if;
  v_slug := v_base;
  perform pg_advisory_xact_lock(hashtext('save_event'));
  while exists (select 1 from public.events where organization_id = v_org and slug = v_slug) loop
    n := n + 1; v_slug := v_base || '-' || n;
  end loop;
  insert into public.events (organization_id, slug, title, description, location, starts_at, ends_at, sector_id, registration, capacity, created_by)
  values (v_org, v_slug, v_title, nullif(trim(p_description), ''), nullif(trim(p_location), ''), v_start, v_end, p_sector,
    coalesce(p_registration, false), p_capacity, auth.uid())
  returning id into v_id;
  return v_id;
end $$;

create function public.set_event_status(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.events where id = p_id for update;
  if v_org is null or not app.oversees(v_org) then
    raise exception 'Só administradores e pastores organizam os eventos.' using errcode = '42501';
  end if;
  if p_status is null or p_status not in ('rascunho', 'publicado', 'cancelado') then raise exception 'Situação inválida.'; end if;
  if p_status = 'rascunho' and exists (select 1 from public.event_registrations where event_id = p_id) then
    raise exception 'Já há pessoas inscritas. Cancele o evento em vez de tirar do site.';
  end if;
  update public.events set status = p_status where id = p_id;
end $$;

-- Só apaga o que ninguém usou.
create function public.delete_event(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.events where id = p_id for update;
  if v_org is null or not app.oversees(v_org) then
    raise exception 'Só administradores e pastores organizam os eventos.' using errcode = '42501';
  end if;
  if exists (select 1 from public.event_registrations where event_id = p_id) then
    raise exception 'Já há pessoas inscritas. Cancele o evento em vez de apagar.';
  end if;
  delete from public.events where id = p_id;
end $$;

-- Totais por evento, só dos que a pessoa pode ver.
create function public.event_totals(p_org uuid) returns table (event_id uuid, people integer, arrived integer)
language sql stable security definer set search_path = '' as $$
  select r.event_id, sum(r.people)::integer, coalesce(sum(r.people) filter (where r.checked_in_at is not null), 0)::integer
  from public.event_registrations r join public.events e on e.id = r.event_id
  where e.organization_id = p_org and app.serves_event(e.organization_id, e.sector_id)
  group by r.event_id
$$;

-- ---------------------------------------------------------------- na porta
alter table public.visitor_journeys drop constraint visitor_journeys_source_check;
alter table public.visitor_journeys add constraint visitor_journeys_source_check check (source in ('qr', 'arca', 'cadastro', 'evento'));

-- Marca (ou desmarca) a chegada. Quem disse que é a primeira vez entra na jornada do visitante, sem duplicar quem já tem cadastro.
create function public.check_in_event(p_id uuid, p_arrived boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.event_registrations; e public.events; v_person uuid;
begin
  select * into r from public.event_registrations where id = p_id for update;
  select * into e from public.events where id = r.event_id;
  if r.id is null or not app.serves_event(e.organization_id, e.sector_id) then
    raise exception 'Você não cuida deste evento.' using errcode = '42501';
  end if;
  if not coalesce(p_arrived, false) then
    update public.event_registrations set checked_in_at = null, checked_in_by = null where id = p_id;
    return;
  end if;
  if e.status <> 'publicado' then raise exception 'Este evento não está publicado.'; end if;
  if r.checked_in_at is not null then return; end if;
  update public.event_registrations set checked_in_at = now(), checked_in_by = auth.uid() where id = p_id;
  if r.first_visit and not exists (
    select 1 from public.people p where p.organization_id = r.organization_id and p.phone = r.phone
      and split_part(lower(p.full_name), ' ', 1) = split_part(lower(r.full_name), ' ', 1)
  ) then
    insert into public.people (organization_id, full_name, phone, kind, consent_on)
    values (r.organization_id, r.full_name, r.phone, 'visitante', app.org_today(r.organization_id)) returning id into v_person; -- o gatilho abre a jornada
    update public.visitor_journeys set source = 'evento', how_found = 'evento' where person_id = v_person and closed_at is null;
  end if;
end $$;

create function public.remove_registration(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_event uuid;
begin
  select r.event_id into v_event from public.event_registrations r join public.events e on e.id = r.event_id
  where r.id = p_id and app.oversees(e.organization_id);
  if v_event is null then raise exception 'Só administradores e pastores tiram uma inscrição.' using errcode = '42501'; end if;
  delete from public.event_registrations where id = p_id;
end $$;

-- ---------------------------------------------------------------- site e ingresso, sem login (só o servidor chama)
create function app.event_over(e public.events) returns boolean
language sql stable set search_path = '' as $$ select coalesce(e.ends_at, e.starts_at + interval '3 hours') <= now() $$;

create function app.public_event(e public.events) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('slug', e.slug, 'title', e.title, 'description', e.description, 'location', e.location,
    'starts_at', e.starts_at, 'ends_at', e.ends_at, 'registration', e.registration, 'cancelled', e.status = 'cancelado',
    'started', e.starts_at <= now(), 'over', app.event_over(e),
    'left', case when e.capacity is not null then greatest(0, e.capacity - (select coalesce(sum(r.people), 0) from public.event_registrations r where r.event_id = e.id)) end)
$$;

create function public.public_events() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(app.public_event(e) order by e.starts_at), '[]') from public.events e
  where e.status = 'publicado' and not app.event_over(e)
    and e.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

create function public.event_by_slug(p_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select app.public_event(e) from public.events e
  where e.slug = p_slug and e.status <> 'rascunho'
    and e.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

create function public.register_for_event(p_slug text, p_name text, p_phone text, p_people integer, p_first_visit boolean, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  e public.events; v_taken integer; v_token uuid; v_people integer := coalesce(p_people, 1);
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_phone text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if length(v_name) not between 2 and 120 then raise exception 'Escreva o seu nome.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Confira o WhatsApp, com o DDD.'; end if;
  if v_people not between 1 and 10 then raise exception 'Cada inscrição vale para até 10 pessoas.'; end if;
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para se inscrever.'; end if;
  -- Trava o evento: duas inscrições ao mesmo tempo não passam do número de vagas.
  select * into e from public.events where slug = p_slug and status = 'publicado'
    and organization_id = (select id from public.organizations order by created_at limit 1) for update;
  if e.id is null or not e.registration or app.event_over(e) then raise exception 'As inscrições deste evento estão encerradas.'; end if;
  if (select count(*) from public.event_registrations where event_id = e.id and created_at > now() - interval '1 hour') >= 400 then
    raise exception 'Recebemos muitas inscrições agora. Tente de novo daqui a pouco.';
  end if;
  if exists (select 1 from public.event_registrations where event_id = e.id and phone = v_phone
    and split_part(lower(full_name), ' ', 1) = split_part(lower(v_name), ' ', 1)) then
    raise exception 'Já existe uma inscrição com este nome e WhatsApp. Na entrada, basta dizer o seu nome.';
  end if;
  if e.capacity is not null then
    select coalesce(sum(people), 0) into v_taken from public.event_registrations where event_id = e.id;
    if v_taken >= e.capacity then raise exception 'As vagas acabaram.'; end if;
    if v_taken + v_people > e.capacity then
      raise exception '%', case when e.capacity - v_taken = 1 then 'Resta só 1 vaga.' else format('Restam só %s vagas.', e.capacity - v_taken) end;
    end if;
  end if;
  insert into public.event_registrations (organization_id, event_id, full_name, phone, people, first_visit)
  values (e.organization_id, e.id, v_name, v_phone, v_people, coalesce(p_first_visit, false)) returning token into v_token;
  return v_token;
end $$;

create function public.event_ticket(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', r.id, 'name', r.full_name, 'people', r.people, 'arrived', r.checked_in_at is not null, 'event', app.public_event(e))
  from public.event_registrations r join public.events e on e.id = r.event_id where r.token = p_token
$$;

-- Quem desiste libera a vaga, e os dados saem do sistema.
create function public.cancel_ticket(p_token uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.event_registrations where token = p_token and checked_in_at is not null) then
    raise exception 'A sua chegada já foi registrada.';
  end if;
  delete from public.event_registrations where token = p_token;
end $$;

-- ---------------------------------------------------------------- auditoria
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    when p_table = 'sector_referrals' then p_row - 'note' - 'person_id'
    when p_table = 'event_registrations' then p_row - 'token' - 'full_name' - 'phone'
    else p_row
  end
$$;
create trigger audit_events after insert or update or delete on public.events for each row execute function app.audit();
create trigger audit_event_registrations after update or delete on public.event_registrations for each row execute function app.audit();
alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals', 'events', 'event_registrations'))
);

-- ---------------------------------------------------------------- permissões
revoke execute on function
  public.save_event(uuid, uuid, text, text, text, date, time, date, time, uuid, boolean, integer), public.set_event_status(uuid, text), public.delete_event(uuid),
  public.event_totals(uuid), public.check_in_event(uuid, boolean), public.remove_registration(uuid),
  public.public_events(), public.event_by_slug(text), public.register_for_event(text, text, text, integer, boolean, boolean), public.event_ticket(uuid), public.cancel_ticket(uuid),
  app.serves_event(uuid, uuid), app.event_over(public.events), app.public_event(public.events)
  from public, anon, authenticated;
grant execute on function
  public.save_event(uuid, uuid, text, text, text, date, time, date, time, uuid, boolean, integer), public.set_event_status(uuid, text), public.delete_event(uuid),
  public.event_totals(uuid), public.check_in_event(uuid, boolean), public.remove_registration(uuid), app.serves_event(uuid, uuid) to authenticated;
grant execute on function
  public.public_events(), public.event_by_slug(text), public.register_for_event(text, text, text, integer, boolean, boolean), public.event_ticket(uuid), public.cancel_ticket(uuid) to service_role;

-- ====================================================================
-- migrations/20261228002500_kids.sql
-- ====================================================================
-- Proclamai360: Kids com entrada e saída.
-- O cadastro da criança fica separado das pessoas da igreja: só a equipe do Kids e quem cuida da igreja inteira veem.
-- Na entrada nasce um código, que vai para o responsável. Na saída, o banco confere o código antes de liberar a criança.

create table public.kids (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  full_name text not null check (length(full_name) between 2 and 120),
  birth_date date not null,
  care text check (length(care) <= 400),                       -- alergias, remédios e cuidados
  guardian_name text not null check (length(guardian_name) between 2 and 120),
  guardian_phone text not null check (guardian_phone ~ '^\d{10,13}$'),
  pickup text check (length(pickup) <= 200),                   -- quem mais pode buscar
  photo_ok boolean not null default false,                     -- o responsável autorizou fotos
  consent_on date not null,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (organization_id, id)
);
create index kids_name_idx on public.kids (organization_id, lower(full_name));

create table public.kid_checkins (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  kid_id uuid not null,
  on_date date not null,
  code text not null check (code ~ '^\d{4}$'),
  in_at timestamptz not null default now(),
  in_by uuid references auth.users (id) on delete set null,
  out_at timestamptz,
  out_by uuid references auth.users (id) on delete set null,
  out_note text check (length(out_note) <= 160),               -- quem levou, quando saiu sem o código
  foreign key (organization_id, kid_id) references public.kids (organization_id, id) on delete cascade
);
create unique index kid_checkins_open_unique on public.kid_checkins (kid_id) where out_at is null;
create index kid_checkins_day_idx on public.kid_checkins (organization_id, on_date);
create index kid_checkins_kid_idx on public.kid_checkins (kid_id, in_at desc);

-- ---------------------------------------------------------------- autorização
create function app.serves_kids(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.oversees(p_org) or exists (
    select 1 from public.sectors s where s.organization_id = p_org and s.slug = 'kids' and app.leads_sector(s.id))
$$;

alter table public.kids enable row level security;
alter table public.kid_checkins enable row level security;
revoke all on public.kids, public.kid_checkins from anon, authenticated;
grant select on public.kids to authenticated;
-- O código não é lido por ninguém: aparece uma vez, na entrada.
grant select (id, organization_id, kid_id, on_date, in_at, in_by, out_at, out_by, out_note) on public.kid_checkins to authenticated;
create policy kids_select on public.kids for select to authenticated using (app.serves_kids(organization_id));
create policy kid_checkins_select on public.kid_checkins for select to authenticated using (app.serves_kids(organization_id));

-- ---------------------------------------------------------------- cadastro
create function public.save_kid(
  p_id uuid, p_org uuid, p_name text, p_birth date, p_care text, p_guardian_name text, p_guardian_phone text, p_pickup text, p_photo_ok boolean, p_consent boolean
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_org; v_id uuid; v_today date;
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_gname text := regexp_replace(trim(coalesce(p_guardian_name, '')), '\s+', ' ', 'g');
  v_phone text := regexp_replace(coalesce(p_guardian_phone, ''), '\D', '', 'g');
begin
  if p_id is not null then select organization_id into v_org from public.kids where id = p_id; end if;
  if v_org is null or not app.serves_kids(v_org) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
  v_today := app.org_today(v_org);
  if length(v_name) not between 2 and 120 then raise exception 'Informe o nome da criança.'; end if;
  if p_birth is null or p_birth > v_today or p_birth < v_today - interval '14 years' then raise exception 'Confira a data de nascimento da criança.'; end if;
  if length(v_gname) not between 2 and 120 then raise exception 'Informe o nome do responsável.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Confira o WhatsApp do responsável, com o DDD.'; end if;
  if exists (select 1 from public.kids where organization_id = v_org and guardian_phone = v_phone and birth_date = p_birth
      and split_part(lower(full_name), ' ', 1) = split_part(lower(v_name), ' ', 1) and id is distinct from p_id) then
    raise exception 'Esta criança já está cadastrada com este responsável.';
  end if;
  if p_id is not null then
    update public.kids set full_name = v_name, birth_date = p_birth, care = nullif(trim(p_care), ''), guardian_name = v_gname,
      guardian_phone = v_phone, pickup = nullif(trim(p_pickup), ''), photo_ok = coalesce(p_photo_ok, false) where id = p_id;
    return p_id;
  end if;
  if not coalesce(p_consent, false) then raise exception 'Confirme que o responsável autorizou o cadastro.'; end if;
  insert into public.kids (organization_id, full_name, birth_date, care, guardian_name, guardian_phone, pickup, photo_ok, consent_on, created_by)
  values (v_org, v_name, p_birth, nullif(trim(p_care), ''), v_gname, v_phone, nullif(trim(p_pickup), ''), coalesce(p_photo_ok, false), v_today, auth.uid())
  returning id into v_id;
  return v_id;
end $$;

-- Quando a família pede para apagar. Some também o histórico de entradas.
create function public.delete_kid(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.kids where id = p_id;
  if v_org is null or not app.serves_kids(v_org) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
  if exists (select 1 from public.kid_checkins where kid_id = p_id and out_at is null and on_date = app.org_today(v_org)) then
    raise exception 'A criança ainda está no Kids. Registre a saída antes.';
  end if;
  delete from public.kids where id = p_id;
end $$;

-- ---------------------------------------------------------------- entrada e saída
-- Devolve o código de retirada. Irmãos (mesmo WhatsApp do responsável) dividem o código do dia.
create function public.kid_check_in(p_kid uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare k public.kids; v_today date; v_code text;
begin
  select * into k from public.kids where id = p_kid;
  if k.id is null or not app.serves_kids(k.organization_id) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
  v_today := app.org_today(k.organization_id);
  perform pg_advisory_xact_lock(hashtext('kid_check_in'));
  -- Saída esquecida em outro dia não impede a entrada de hoje.
  update public.kid_checkins set out_at = now(), out_by = auth.uid(), out_note = 'Saída não registrada no dia'
  where kid_id = p_kid and out_at is null and on_date < v_today;
  if exists (select 1 from public.kid_checkins where kid_id = p_kid and out_at is null) then raise exception 'Esta criança já entrou.'; end if;
  select c.code into v_code from public.kid_checkins c join public.kids s on s.id = c.kid_id
  where c.organization_id = k.organization_id and c.on_date = v_today and c.out_at is null and s.guardian_phone = k.guardian_phone limit 1;
  while v_code is null loop
    v_code := lpad((('x' || substr(md5(gen_random_uuid()::text), 1, 8))::bit(32)::bigint % 10000)::text, 4, '0');
    if exists (select 1 from public.kid_checkins where organization_id = k.organization_id and on_date = v_today and code = v_code) then v_code := null; end if;
  end loop;
  insert into public.kid_checkins (organization_id, kid_id, on_date, code, in_by) values (k.organization_id, p_kid, v_today, v_code, auth.uid());
  return v_code;
end $$;

-- Libera com o código. Sem ele, exige escrever quem levou, e isso fica registrado.
create function public.kid_check_out(p_id uuid, p_code text, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.kid_checkins; v_code text := trim(coalesce(p_code, '')); v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  select * into c from public.kid_checkins where id = p_id for update;
  if c.id is null or not app.serves_kids(c.organization_id) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
  if c.out_at is not null then raise exception 'A saída já foi registrada.'; end if;
  if v_code <> '' then
    if v_code <> c.code then raise exception 'O código não confere. Não libere a criança.'; end if;
    v_note := null;
  elsif length(coalesce(v_note, '')) < 5 then
    raise exception 'Digite o código ou escreva quem está levando a criança.';
  end if;
  update public.kid_checkins set out_at = now(), out_by = auth.uid(), out_note = v_note where id = p_id;
end $$;

-- ---------------------------------------------------------------- auditoria
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    when p_table = 'sector_referrals' then p_row - 'note' - 'person_id'
    when p_table = 'event_registrations' then p_row - 'token' - 'full_name' - 'phone'
    when p_table = 'kids' then p_row - 'full_name' - 'birth_date' - 'care' - 'guardian_name' - 'guardian_phone' - 'pickup'
    when p_table = 'kid_checkins' then p_row - 'code' - 'out_note'
    else p_row
  end
$$;
create trigger audit_kids after insert or update or delete on public.kids for each row execute function app.audit();
create trigger audit_kid_checkins after insert or update or delete on public.kid_checkins for each row execute function app.audit();
alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals', 'events', 'event_registrations', 'kids', 'kid_checkins'))
);

-- ---------------------------------------------------------------- permissões
revoke execute on function
  public.save_kid(uuid, uuid, text, date, text, text, text, text, boolean, boolean), public.delete_kid(uuid), public.kid_check_in(uuid), public.kid_check_out(uuid, text, text),
  app.serves_kids(uuid) from public, anon;
grant execute on function
  public.save_kid(uuid, uuid, text, date, text, text, text, text, boolean, boolean), public.delete_kid(uuid), public.kid_check_in(uuid), public.kid_check_out(uuid, text, text),
  app.serves_kids(uuid) to authenticated;

-- ====================================================================
-- migrations/20261228002600_aviso_das_escalas.sql
-- ====================================================================
-- Proclamai360: aviso das escalas no celular de quem serve, sem login.
-- A pessoa ativa pelo link da escala. O celular fica ligado a ela e recebe os avisos das próximas escalas de qualquer setor.

create table public.roster_devices (
  id uuid primary key default gen_random_uuid(),
  person_id uuid not null references public.people (id) on delete cascade,
  -- Só os serviços de aviso dos navegadores, como em push_devices.
  endpoint text not null check (
    length(endpoint) <= 1000
    and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/'
  ),
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{80,100}$'),
  auth text not null check (auth ~ '^[A-Za-z0-9_-]{16,40}$'),
  created_at timestamptz not null default now(),
  unique (person_id, endpoint)                               -- um celular pode servir a duas pessoas da mesma casa
);
create index roster_devices_endpoint_idx on public.roster_devices (endpoint);

create table public.roster_reminders (
  roster_id uuid not null references public.rosters (id) on delete cascade,
  person_id uuid not null references public.people (id) on delete cascade,
  kind text not null check (kind in ('responder', 'vespera')),
  on_date date not null,                                     -- dia da escala: se mudar, avisa de novo
  sent_at timestamptz not null default now(),
  primary key (roster_id, person_id, kind, on_date)
);
alter table public.roster_devices enable row level security;
alter table public.roster_reminders enable row level security;
revoke all on public.roster_devices, public.roster_reminders from anon, authenticated;

-- ---------------------------------------------------------------- quem tem o link
create function app.roster_token_person(p_token uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select rp.person_id from public.roster_people rp join public.rosters r on r.id = rp.roster_id
  where rp.token = p_token and r.on_date >= app.org_today(r.organization_id)
$$;

create function public.save_roster_device(p_token uuid, p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_person uuid := app.roster_token_person(p_token);
begin
  if v_person is null then raise exception 'Esta escala não está mais aberta para resposta.'; end if;
  insert into public.roster_devices (person_id, endpoint, p256dh, auth) values (v_person, p_endpoint, p_p256dh, p_auth)
  on conflict (person_id, endpoint) do update set p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
  delete from public.roster_devices where person_id = v_person
    and id not in (select id from public.roster_devices where person_id = v_person order by created_at desc, id limit 5);
end $$;

create function public.has_roster_device(p_token uuid, p_endpoint text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.roster_devices where person_id = app.roster_token_person(p_token) and endpoint = p_endpoint)
$$;

create function public.remove_roster_device(p_token uuid, p_endpoint text) returns void
language sql security definer set search_path = '' as $$
  delete from public.roster_devices where person_id = app.roster_token_person(p_token) and endpoint = p_endpoint
$$;

-- O mesmo navegador pode ter ativado só os avisos da escala: Minha conta confere se os lembretes dela estão ligados.
create function public.has_push_device(p_endpoint text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.push_devices where user_id = auth.uid() and endpoint = p_endpoint)
$$;

-- ---------------------------------------------------------------- só o servidor
create or replace function public.drop_push_device(p_endpoint text) returns void
language sql security definer set search_path = '' as $$
  delete from public.push_devices where endpoint = p_endpoint;
  delete from public.roster_devices where endpoint = p_endpoint;
$$;

-- Avisos de hoje, uma linha por celular, já marcados como enviados: três dias antes para quem não respondeu, e na véspera
-- para todos, menos quem disse que não pode.
create function public.claim_roster_reminders()
returns table (endpoint text, p256dh text, auth text, kind text, token uuid, sector text, roles text, starts_at time, pending boolean)
language sql volatile security definer set search_path = '' as $$
  with due as (
    select r.id as roster_id, rp.person_id, r.on_date, s.name as sector, r.starts_at,
      case r.on_date - app.org_today(r.organization_id) when 1 then 'vespera' else 'responder' end as kind,
      (array_agg(rp.token order by (rp.status = 'pendente') desc, d.sort, d.id))[1] as token,
      string_agg(d.name, ', ' order by d.sort, d.id) as roles, bool_or(rp.status = 'pendente') as pending
    from public.rosters r
    join public.roster_people rp on rp.roster_id = r.id and rp.status <> 'recusado'
    join public.duty_roles d on d.id = rp.role_id
    join public.sectors s on s.id = r.sector_id
    join public.people p on p.id = rp.person_id and p.is_active
    where r.on_date - app.org_today(r.organization_id) in (1, 3)
      and exists (select 1 from public.roster_devices v where v.person_id = rp.person_id)
    group by r.id, rp.person_id, s.name
  ), claimed as (
    insert into public.roster_reminders (roster_id, person_id, kind, on_date)
    select u.roster_id, u.person_id, u.kind, u.on_date from due u where u.kind = 'vespera' or u.pending
    on conflict do nothing
    returning roster_reminders.roster_id, roster_reminders.person_id
  )
  select v.endpoint, v.p256dh, v.auth, u.kind, u.token, u.sector, u.roles, u.starts_at, u.pending
  from claimed c join due u using (roster_id, person_id) join public.roster_devices v on v.person_id = u.person_id
$$;

-- Celulares de quem cuida do setor, para avisar na hora que alguém não pode.
create function public.roster_leader_devices(p_token uuid)
returns table (endpoint text, p256dh text, auth text, roster_id uuid, sector text, role text, on_date date)
language sql stable security definer set search_path = '' as $$
  select v.endpoint, v.p256dh, v.auth, r.id, s.name, d.name, r.on_date
  from public.roster_people rp
  join public.rosters r on r.id = rp.roster_id
  join public.sectors s on s.id = r.sector_id
  join public.duty_roles d on d.id = rp.role_id
  cross join lateral public.push_devices_of_sector(r.sector_id) v
  where rp.token = p_token and rp.status = 'recusado'
$$;

revoke execute on function
  app.roster_token_person(uuid), public.save_roster_device(uuid, text, text, text), public.has_roster_device(uuid, text),
  public.remove_roster_device(uuid, text), public.has_push_device(text), public.drop_push_device(text),
  public.claim_roster_reminders(), public.roster_leader_devices(uuid)
  from public, anon, authenticated;
grant execute on function public.save_roster_device(uuid, text, text, text), public.has_roster_device(uuid, text), public.remove_roster_device(uuid, text) to anon, authenticated;
grant execute on function public.has_push_device(text) to authenticated;
grant execute on function public.drop_push_device(text), public.claim_roster_reminders(), public.roster_leader_devices(uuid) to service_role;

-- ====================================================================
-- migrations/20261228002700_ensinai.sql
-- ====================================================================
-- Proclamai360: Ensinai. Cursos com aulas em vídeo, notas e portal do aluno.
-- O vídeo fica no YouTube (pode ser não listado) e aqui só entra o código dele.
-- O aluno não tem senha: a inscrição devolve um link pessoal, que abre as aulas, o andamento e as notas.

create table public.courses (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,70}$'),
  title text not null check (length(title) between 2 and 100),
  description text check (length(description) <= 3000),
  teacher text check (length(teacher) <= 120),
  published boolean not null default false,
  enrollment boolean not null default true,                  -- aceita novos alunos
  open_lessons boolean not null default false,               -- qualquer pessoa assiste, sem inscrição
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (organization_id, id),
  unique (organization_id, slug)
);

create table public.lessons (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  course_id uuid not null,
  position integer not null,
  title text not null check (length(title) between 2 and 120),
  body text check (length(body) <= 5000),
  video_id text check (video_id ~ '^[A-Za-z0-9_-]{11}$'),
  material_url text check (length(material_url) <= 1000 and material_url ~ '^https://'),
  release_on date,                                           -- vazio: já liberada
  created_at timestamptz not null default now(),
  foreign key (organization_id, course_id) references public.courses (organization_id, id) on delete cascade
);
create index lessons_course_idx on public.lessons (course_id, position);

create table public.students (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  token uuid not null unique default gen_random_uuid(),      -- o link do portal
  full_name text not null check (length(full_name) between 2 and 120),
  phone text not null check (phone ~ '^\d{10,13}$'),
  created_at timestamptz not null default now(),             -- também é quando autorizou o uso dos dados
  unique (organization_id, id)
);
create unique index students_same_person on public.students (organization_id, phone, split_part(lower(full_name), ' ', 1));

create table public.course_students (
  course_id uuid not null,
  student_id uuid not null,
  organization_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (course_id, student_id),
  foreign key (organization_id, course_id) references public.courses (organization_id, id) on delete cascade,
  foreign key (organization_id, student_id) references public.students (organization_id, id) on delete cascade
);
create index course_students_student_idx on public.course_students (student_id);

create table public.lesson_views (
  lesson_id uuid not null references public.lessons (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  seen_at timestamptz not null default now(),
  primary key (lesson_id, student_id)
);
create index lesson_views_student_idx on public.lesson_views (student_id);

create table public.assessments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  course_id uuid not null,
  title text not null check (length(title) between 2 and 100),
  max_grade numeric(5, 2) not null default 10 check (max_grade > 0 and max_grade <= 100),
  created_at timestamptz not null default now(),
  foreign key (organization_id, course_id) references public.courses (organization_id, id) on delete cascade
);
create index assessments_course_idx on public.assessments (course_id, created_at);

create table public.grades (
  assessment_id uuid not null references public.assessments (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  grade numeric(5, 2) not null check (grade >= 0),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null,
  primary key (assessment_id, student_id)
);
create index grades_student_idx on public.grades (student_id);

-- ---------------------------------------------------------------- autorização
create function app.teaches(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app.oversees(p_org) or exists (
    select 1 from public.sectors s where s.organization_id = p_org and s.slug = 'ensinai' and app.leads_sector(s.id)), false)
$$;
-- Levanta o erro de uma vez, para as funções abaixo.
create function app.require_teacher(p_org uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_org is null or not app.teaches(p_org) then raise exception 'Você não cuida do Ensinai.' using errcode = '42501'; end if;
end $$;

alter table public.courses enable row level security;
alter table public.lessons enable row level security;
alter table public.students enable row level security;
alter table public.course_students enable row level security;
alter table public.lesson_views enable row level security;
alter table public.assessments enable row level security;
alter table public.grades enable row level security;
revoke all on public.courses, public.lessons, public.students, public.course_students, public.lesson_views, public.assessments, public.grades from anon, authenticated;
grant select on public.courses, public.lessons, public.students, public.course_students, public.lesson_views, public.assessments, public.grades to authenticated;
create policy courses_select on public.courses for select to authenticated using (app.teaches(organization_id));
create policy lessons_select on public.lessons for select to authenticated using (app.teaches(organization_id));
create policy students_select on public.students for select to authenticated using (app.teaches(organization_id));
create policy course_students_select on public.course_students for select to authenticated using (app.teaches(organization_id));
create policy assessments_select on public.assessments for select to authenticated using (app.teaches(organization_id));
create policy lesson_views_select on public.lesson_views for select to authenticated
  using (exists (select 1 from public.lessons l where l.id = lesson_id)); -- vale o RLS da aula
create policy grades_select on public.grades for select to authenticated
  using (exists (select 1 from public.assessments a where a.id = assessment_id)); -- vale o RLS da avaliação

-- ---------------------------------------------------------------- cursos e aulas
-- Cria (sem p_id) ou altera. O endereço nasce do título e não muda depois, porque já pode ter sido enviado.
create function public.save_course(p_id uuid, p_org uuid, p_title text, p_description text, p_teacher text, p_enrollment boolean, p_open_lessons boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_org; v_base text; v_slug text; v_id uuid; n integer := 1;
  v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select organization_id into v_org from public.courses where id = p_id; end if;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome do curso.'; end if;
  if p_id is not null then
    update public.courses set title = v_title, description = nullif(trim(p_description), ''), teacher = nullif(trim(p_teacher), ''),
      enrollment = coalesce(p_enrollment, false), open_lessons = coalesce(p_open_lessons, false) where id = p_id;
    return p_id;
  end if;
  v_base := trim(both '-' from left(regexp_replace(translate(lower(v_title), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+', '-', 'g'), 60));
  if length(v_base) < 2 then v_base := 'curso'; end if;
  v_slug := v_base;
  perform pg_advisory_xact_lock(hashtext('save_course'));
  while exists (select 1 from public.courses where organization_id = v_org and slug = v_slug) loop
    n := n + 1; v_slug := v_base || '-' || n;
  end loop;
  insert into public.courses (organization_id, slug, title, description, teacher, enrollment, open_lessons, created_by)
  values (v_org, v_slug, v_title, nullif(trim(p_description), ''), nullif(trim(p_teacher), ''), coalesce(p_enrollment, false), coalesce(p_open_lessons, false), auth.uid())
  returning id into v_id;
  return v_id;
end $$;

create function public.publish_course(p_id uuid, p_published boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.courses where id = p_id));
  if p_published and not exists (select 1 from public.lessons where course_id = p_id) then
    raise exception 'Coloque pelo menos uma aula antes de publicar.';
  end if;
  update public.courses set published = coalesce(p_published, false) where id = p_id;
end $$;

-- Só apaga o que ninguém usou.
create function public.delete_course(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.courses where id = p_id));
  if exists (select 1 from public.course_students where course_id = p_id) then
    raise exception 'Este curso tem alunos. Tire do site em vez de apagar.';
  end if;
  delete from public.courses where id = p_id;
end $$;

create function public.save_lesson(p_id uuid, p_course uuid, p_title text, p_body text, p_video text, p_material text, p_release date) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_course uuid := p_course; v_org uuid; v_id uuid := p_id; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select course_id into v_course from public.lessons where id = p_id; end if;
  select organization_id into v_org from public.courses where id = v_course for update;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 120 then raise exception 'Informe o nome da aula.'; end if;
  if nullif(trim(p_body), '') is null and nullif(p_video, '') is null and nullif(p_material, '') is null then
    raise exception 'Coloque o vídeo, o texto ou o material da aula.';
  end if;
  if p_id is not null then
    update public.lessons set title = v_title, body = nullif(trim(p_body), ''), video_id = nullif(p_video, ''), material_url = nullif(p_material, ''), release_on = p_release
    where id = p_id;
  else
    insert into public.lessons (organization_id, course_id, position, title, body, video_id, material_url, release_on)
    values (v_org, v_course, (select coalesce(max(position), 0) + 1 from public.lessons where course_id = v_course),
      v_title, nullif(trim(p_body), ''), nullif(p_video, ''), nullif(p_material, ''), p_release) returning id into v_id;
  end if;
  return v_id;
end $$;

-- Troca de lugar com a aula vizinha.
create function public.move_lesson(p_id uuid, p_up boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.lessons; o public.lessons;
begin
  select * into l from public.lessons where id = p_id;
  perform app.require_teacher(l.organization_id);
  perform 1 from public.courses where id = l.course_id for update;
  select * into l from public.lessons where id = p_id;
  if p_up then select * into o from public.lessons where course_id = l.course_id and position < l.position order by position desc limit 1;
  else select * into o from public.lessons where course_id = l.course_id and position > l.position order by position limit 1; end if;
  if o.id is null then return; end if;
  update public.lessons set position = case id when l.id then o.position else l.position end where id in (l.id, o.id);
end $$;

create function public.delete_lesson(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.lessons where id = p_id));
  delete from public.lessons where id = p_id;
end $$;

-- ---------------------------------------------------------------- alunos
-- Acha pelo WhatsApp e primeiro nome, ou cadastra; depois põe no curso. `created` diz se o aluno é novo no Ensinai.
create function app.enroll(p_course public.courses, p_name text, p_phone text, out student uuid, out created boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_phone text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if length(v_name) not between 2 and 120 then raise exception 'Escreva o nome.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Confira o WhatsApp, com o DDD.'; end if;
  insert into public.students (organization_id, full_name, phone) values (p_course.organization_id, v_name, v_phone)
  on conflict (organization_id, phone, split_part(lower(full_name), ' ', 1)) do nothing returning id into student;
  created := student is not null;
  if not created then
    select id into student from public.students where organization_id = p_course.organization_id and phone = v_phone
      and split_part(lower(full_name), ' ', 1) = split_part(lower(v_name), ' ', 1);
  end if;
  insert into public.course_students (course_id, student_id, organization_id) values (p_course.id, student, p_course.organization_id) on conflict do nothing;
end $$;

create function public.add_student(p_course uuid, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.courses; r record;
begin
  select * into c from public.courses where id = p_course;
  perform app.require_teacher(c.organization_id);
  if not coalesce(p_consent, false) then raise exception 'Confirme que a pessoa autorizou o cadastro.'; end if;
  select * into r from app.enroll(c, p_name, p_phone);
  return r.student;
end $$;

-- Tira do curso com as notas e o andamento dele. Sem outro curso, o cadastro do aluno também some.
create function public.remove_student(p_course uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.course_students where course_id = p_course and student_id = p_student));
  delete from public.grades g using public.assessments a where a.id = g.assessment_id and a.course_id = p_course and g.student_id = p_student;
  delete from public.lesson_views v using public.lessons l where l.id = v.lesson_id and l.course_id = p_course and v.student_id = p_student;
  delete from public.course_students where course_id = p_course and student_id = p_student;
  delete from public.students s where s.id = p_student and not exists (select 1 from public.course_students where student_id = p_student);
end $$;

-- Se o link do aluno vazar, este cria outro e o antigo para de funcionar.
create function public.renew_student_link(p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.students where id = p_student));
  update public.students set token = gen_random_uuid() where id = p_student;
end $$;

-- ---------------------------------------------------------------- avaliações e notas
create function public.save_assessment(p_id uuid, p_course uuid, p_title text, p_max numeric) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_course uuid := p_course; v_org uuid; v_id uuid := p_id; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select course_id into v_course from public.assessments where id = p_id; end if;
  select organization_id into v_org from public.courses where id = v_course;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome da avaliação.'; end if;
  if p_max is null or p_max <= 0 or p_max > 100 then raise exception 'A nota máxima vai até 100.'; end if;
  if p_id is not null then
    if exists (select 1 from public.grades where assessment_id = p_id and grade > p_max) then raise exception 'Já há notas maiores que esse máximo.'; end if;
    update public.assessments set title = v_title, max_grade = p_max where id = p_id;
  else
    insert into public.assessments (organization_id, course_id, title, max_grade) values (v_org, v_course, v_title, p_max) returning id into v_id;
  end if;
  return v_id;
end $$;

create function public.delete_assessment(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.assessments where id = p_id));
  delete from public.assessments where id = p_id;
end $$;

-- p_grades: [{"student": "...", "grade": 8.5}]. Nota nula apaga a que havia.
create function public.save_grades(p_assessment uuid, p_grades jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.assessments; g record;
begin
  select * into a from public.assessments where id = p_assessment for update;
  perform app.require_teacher(a.organization_id);
  for g in select * from jsonb_to_recordset(p_grades) as x(student uuid, grade numeric) loop
    if not exists (select 1 from public.course_students where course_id = a.course_id and student_id = g.student) then raise exception 'Um dos alunos não está neste curso.'; end if;
    if g.grade is null then
      delete from public.grades where assessment_id = a.id and student_id = g.student;
    elsif g.grade < 0 or g.grade > a.max_grade then
      raise exception 'As notas desta avaliação vão de 0 a %.', replace(trim_scale(a.max_grade)::text, '.', ',');
    else
      insert into public.grades (assessment_id, student_id, grade, updated_by) values (a.id, g.student, g.grade, auth.uid())
      on conflict (assessment_id, student_id) do update set grade = excluded.grade, updated_at = now(), updated_by = excluded.updated_by
      where grades.grade <> excluded.grade;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- site e portal do aluno, sem login (só o servidor chama)
-- As aulas em ordem. O conteúdo só vai junto quando a aula está liberada e p_full.
create function app.course_lessons(p_course public.courses, p_full boolean, p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(
    jsonb_build_object('id', l.id, 'title', l.title, 'release_on', case when l.release_on > d.today then l.release_on end)
    || case when p_full and (l.release_on is null or l.release_on <= d.today)
      then jsonb_build_object('body', l.body, 'video', l.video_id, 'material', l.material_url,
        'seen', exists (select 1 from public.lesson_views v where v.lesson_id = l.id and v.student_id = p_student))
      else '{}' end
    order by l.position), '[]')
  from public.lessons l cross join (select app.org_today(p_course.organization_id) as today) d where l.course_id = p_course.id
$$;

create function app.public_course(c public.courses) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('slug', c.slug, 'title', c.title, 'description', c.description, 'teacher', c.teacher,
    'enrollment', c.enrollment, 'open', c.open_lessons, 'lessons', (select count(*) from public.lessons where course_id = c.id))
$$;

create function public.public_courses() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(app.public_course(c) order by c.created_at desc), '[]') from public.courses c
  where c.published and (c.enrollment or c.open_lessons)
    and c.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

create function public.course_by_slug(p_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select app.public_course(c) || jsonb_build_object('list', app.course_lessons(c, c.open_lessons, null)) from public.courses c
  where c.slug = p_slug and c.published
    and c.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

-- Devolve o link do aluno novo. Quem já era aluno fica inscrito, mas recebe nulo: o link dele mostra as notas e não sai para qualquer um que saiba o telefone.
create function public.enroll_in_course(p_slug text, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.courses; r record;
begin
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para se inscrever.'; end if;
  select * into c from public.courses where slug = p_slug and published
    and organization_id = (select id from public.organizations order by created_at limit 1) for update;
  if c.id is null or not c.enrollment then raise exception 'As inscrições deste curso estão encerradas.'; end if;
  if (select count(*) from public.course_students where course_id = c.id and created_at > now() - interval '1 hour') >= 300 then
    raise exception 'Recebemos muitas inscrições agora. Tente de novo daqui a pouco.';
  end if;
  select * into r from app.enroll(c, p_name, p_phone);
  return case when r.created then (select token from public.students where id = r.student) end;
end $$;

create function public.student_portal(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', s.full_name,
    'courses', (select coalesce(jsonb_agg(app.public_course(c) || jsonb_build_object(
        'list', app.course_lessons(c, true, s.id),
        'grades', (select coalesce(jsonb_agg(jsonb_build_object('title', a.title, 'max', a.max_grade, 'grade', g.grade) order by a.created_at), '[]')
          from public.assessments a left join public.grades g on g.assessment_id = a.id and g.student_id = s.id where a.course_id = c.id))
        order by cs.created_at desc), '[]')
      from public.course_students cs join public.courses c on c.id = cs.course_id where cs.student_id = s.id and c.published),
    'others', (select coalesce(jsonb_agg(app.public_course(c) order by c.created_at desc), '[]') from public.courses c
      where c.organization_id = s.organization_id and c.published and c.enrollment
        and not exists (select 1 from public.course_students cs where cs.course_id = c.id and cs.student_id = s.id)))
  from public.students s where s.token = p_token
$$;

-- Aluno que já tem o link entra em outro curso com um toque.
create function public.student_enroll(p_token uuid, p_slug text) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.students; c public.courses;
begin
  select * into s from public.students where token = p_token;
  select * into c from public.courses where organization_id = s.organization_id and slug = p_slug and published and enrollment;
  if c.id is null then raise exception 'As inscrições deste curso estão encerradas.'; end if;
  insert into public.course_students (course_id, student_id, organization_id) values (c.id, s.id, s.organization_id) on conflict do nothing;
end $$;

create function public.mark_lesson(p_token uuid, p_lesson uuid, p_seen boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_student uuid;
begin
  select s.id into v_student from public.students s
    join public.course_students cs on cs.student_id = s.id
    join public.courses c on c.id = cs.course_id and c.published
    join public.lessons l on l.course_id = c.id and l.id = p_lesson and (l.release_on is null or l.release_on <= app.org_today(l.organization_id))
  where s.token = p_token;
  if v_student is null then raise exception 'Esta aula não está liberada para você.'; end if;
  if p_seen then insert into public.lesson_views (lesson_id, student_id) values (p_lesson, v_student) on conflict do nothing;
  else delete from public.lesson_views where lesson_id = p_lesson and student_id = v_student; end if;
end $$;

-- ---------------------------------------------------------------- auditoria
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    when p_table = 'sector_referrals' then p_row - 'note' - 'person_id'
    when p_table = 'event_registrations' then p_row - 'token' - 'full_name' - 'phone'
    when p_table = 'kids' then p_row - 'full_name' - 'birth_date' - 'care' - 'guardian_name' - 'guardian_phone' - 'pickup'
    when p_table = 'kid_checkins' then p_row - 'code' - 'out_note'
    when p_table = 'students' then p_row - 'token' - 'full_name' - 'phone'
    else p_row
  end
$$;
create trigger audit_courses after insert or update or delete on public.courses for each row execute function app.audit();
create trigger audit_lessons after insert or update or delete on public.lessons for each row execute function app.audit();
create trigger audit_students after update or delete on public.students for each row execute function app.audit();
create trigger audit_assessments after insert or update or delete on public.assessments for each row execute function app.audit();
alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals', 'events', 'event_registrations', 'kids', 'kid_checkins',
        'courses', 'lessons', 'students', 'assessments'))
);

-- ---------------------------------------------------------------- permissões
revoke execute on function
  app.teaches(uuid), app.require_teacher(uuid), app.enroll(public.courses, text, text), app.course_lessons(public.courses, boolean, uuid), app.public_course(public.courses),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean), public.publish_course(uuid, boolean), public.delete_course(uuid),
  public.save_lesson(uuid, uuid, text, text, text, text, date), public.move_lesson(uuid, boolean), public.delete_lesson(uuid),
  public.add_student(uuid, text, text, boolean), public.remove_student(uuid, uuid), public.renew_student_link(uuid),
  public.save_assessment(uuid, uuid, text, numeric), public.delete_assessment(uuid), public.save_grades(uuid, jsonb),
  public.public_courses(), public.course_by_slug(text), public.enroll_in_course(text, text, text, boolean), public.student_portal(uuid),
  public.student_enroll(uuid, text), public.mark_lesson(uuid, uuid, boolean)
  from public, anon, authenticated;
grant execute on function
  app.teaches(uuid),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean), public.publish_course(uuid, boolean), public.delete_course(uuid),
  public.save_lesson(uuid, uuid, text, text, text, text, date), public.move_lesson(uuid, boolean), public.delete_lesson(uuid),
  public.add_student(uuid, text, text, boolean), public.remove_student(uuid, uuid), public.renew_student_link(uuid),
  public.save_assessment(uuid, uuid, text, numeric), public.delete_assessment(uuid), public.save_grades(uuid, jsonb) to authenticated;
grant execute on function
  public.public_courses(), public.course_by_slug(text), public.enroll_in_course(text, text, text, boolean), public.student_portal(uuid),
  public.student_enroll(uuid, text), public.mark_lesson(uuid, uuid, boolean) to service_role;

-- ====================================================================
-- migrations/20261228002800_meus_dados.sql
-- ====================================================================
-- Minha conta: cada pessoa vê e corrige os próprios dados.
-- E-mail de entrada, situação na igreja e acessos continuam nas mãos de quem administra.

create function public.my_person(p_org uuid)
returns table (full_name text, phone text, birth_date date, kind text)
language sql stable security definer set search_path = '' as $$
  select coalesce(p.full_name, pr.full_name), p.phone, p.birth_date, p.kind
  from public.profiles pr
  left join public.people p on p.organization_id = p_org and p.user_id = pr.id
  where pr.id = auth.uid() and app.in_church(p_org) and app.mfa_satisfied(p_org)
$$;

create function public.save_my_data(p_org uuid, p_name text, p_phone text, p_birth date)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := trim(coalesce(p_name, ''));
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
  v_today date := app.org_today(p_org);
  v_person uuid; v_email text;
begin
  if auth.uid() is null then raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000'; end if;
  if not (app.in_church(p_org) and app.mfa_satisfied(p_org)) then
    raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501';
  end if;
  if length(v_name) not between 2 and 120 then raise exception 'Informe o nome completo.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Informe o telefone com DDD.'; end if;
  if p_birth > v_today or p_birth <= '1900-01-01' then raise exception 'Confira a data de nascimento.'; end if;

  select id into v_person from public.people where organization_id = p_org and user_id = auth.uid();
  if v_person is null then
    -- Mesma regra de grant_access: o cadastro com este e-mail e sem login é o da própria pessoa.
    select lower(email) into v_email from auth.users where id = auth.uid();
    select id into v_person from public.people
      where organization_id = p_org and user_id is null and email = v_email order by created_at limit 1;
  end if;
  if v_person is null then
    insert into public.people (organization_id, user_id, full_name, phone, email, birth_date, consent_on, created_by)
    values (p_org, auth.uid(), v_name, v_phone, v_email, p_birth, v_today, auth.uid());
  else
    update public.people set user_id = auth.uid(), full_name = v_name, phone = v_phone, birth_date = p_birth where id = v_person;
  end if;
  -- O financeiro mostra o nome do perfil.
  update public.profiles set full_name = v_name where id = auth.uid();
end $$;

revoke execute on function public.my_person(uuid), public.save_my_data(uuid, text, text, date) from public, anon;
grant execute on function public.my_person(uuid), public.save_my_data(uuid, text, text, date) to authenticated;

-- ====================================================================
-- migrations/20261228002900_configuracoes_grupos.sql
-- ====================================================================
-- Configurações: quem administra cria, renomeia, desativa e reativa arcas e setores.
-- O endereço (slug) nasce do nome e não muda ao renomear: links antigos e regras de Kids, Ensinai, Consolidação e Libertai continuam valendo.

create function app.new_slug(p_name text) returns text
language sql immutable set search_path = '' as $$
  select trim(both '-' from left(regexp_replace(
    translate(lower(trim(p_name)), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+', '-', 'g'), 30))
$$;

create function public.save_group(p_org uuid, p_type text, p_id uuid, p_name text, p_description text default null, p_color text default null, p_for_leaders boolean default false)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := trim(coalesce(p_name, ''));
  v_id uuid := p_id; v_base text; v_slug text; n integer := 1;
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if p_type is null or p_type not in ('setor', 'arca') then raise exception 'Escolha setor ou arca.'; end if;
  if length(v_name) not between 2 and 80 then raise exception 'Informe o nome.'; end if;
  if p_type = 'arca' and coalesce(p_color, '') !~ '^#[0-9a-f]{6}$' then raise exception 'Escolha a cor da arca.'; end if;
  if (p_type = 'setor' and exists (select 1 from public.sectors where organization_id = p_org and lower(name) = lower(v_name) and id is distinct from p_id))
    or (p_type = 'arca' and exists (select 1 from public.arks where organization_id = p_org and lower(name) = lower(v_name) and id is distinct from p_id)) then
    raise exception 'Já existe um cadastro com este nome. Se estiver desativado, use Reativar.';
  end if;

  if v_id is null then
    v_base := app.new_slug(v_name);
    if length(v_base) < 2 then v_base := p_type; end if;
    v_slug := v_base;
    while (p_type = 'setor' and exists (select 1 from public.sectors where organization_id = p_org and slug = v_slug))
      or (p_type = 'arca' and exists (select 1 from public.arks where organization_id = p_org and slug = v_slug)) loop
      n := n + 1; v_slug := v_base || '-' || n;
    end loop;
    if p_type = 'setor' then
      insert into public.sectors (organization_id, slug, name, description, sort)
      values (p_org, v_slug, v_name, nullif(trim(p_description), ''), (select coalesce(max(sort), 0) + 1 from public.sectors where organization_id = p_org)) returning id into v_id;
    else
      insert into public.arks (organization_id, slug, name, color, for_leaders, sort)
      values (p_org, v_slug, v_name, p_color, coalesce(p_for_leaders, false), (select coalesce(max(sort), 0) + 1 from public.arks where organization_id = p_org)) returning id into v_id;
    end if;
  else
    if p_type = 'setor' then
      update public.sectors set name = v_name, description = nullif(trim(p_description), '') where id = v_id and organization_id = p_org;
    else
      update public.arks set name = v_name, color = p_color, for_leaders = coalesce(p_for_leaders, false) where id = v_id and organization_id = p_org;
    end if;
    if not found then raise exception 'Cadastro não encontrado.'; end if;
  end if;
  return v_id;
end $$;

create function public.set_group_active(p_org uuid, p_type text, p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if not p_active and exists (select 1 from public.access_grants g where g.organization_id = p_org and g.revoked_at is null
      and p_id = case p_type when 'setor' then g.sector_id when 'arca' then g.ark_id end) then
    raise exception 'Ainda há líder ou auxiliar aqui. Retire o acesso em Usuários e depois desative.';
  end if;
  if p_type = 'setor' then update public.sectors set is_active = p_active where id = p_id and organization_id = p_org;
  else update public.arks set is_active = p_active where id = p_id and organization_id = p_org and p_type = 'arca'; end if;
  if not found then raise exception 'Cadastro não encontrado.'; end if;
end $$;

revoke execute on function app.new_slug(text) from public, anon, authenticated;
revoke execute on function public.save_group(uuid, text, uuid, text, text, text, boolean), public.set_group_active(uuid, text, uuid, boolean) from public, anon;
grant execute on function public.save_group(uuid, text, uuid, text, text, text, boolean), public.set_group_active(uuid, text, uuid, boolean) to authenticated;

-- ====================================================================
-- migrations/20261228003000_avisos.sql
-- ====================================================================
-- Proclamai360: escolher quais avisos a igreja manda e completar os que faltavam.
-- Sem linha na tabela, o aviso está ligado: a igreja só guarda o que desligou.

create table public.notices_off (
  organization_id uuid not null references public.organizations (id) on delete cascade,
  kind text not null check (kind in (
    'arca_antes', 'arca_depois', 'arcas_semana', 'visitante_novo', 'visitante_responsavel', 'visitante_prazo',
    'encaminhamento', 'escala_servir', 'escala_recusa', 'escala_pendente', 'evento_vespera', 'ensinai_inscricao',
    'contas_vencer', 'despesa_aprovar')),
  primary key (organization_id, kind)
);
alter table public.notices_off enable row level security;
revoke all on public.notices_off from anon, authenticated;
grant select on public.notices_off to authenticated;
create policy notices_off_select on public.notices_off for select to authenticated using (app.in_church(organization_id));

create function app.notice_on(p_org uuid, p_kind text) returns boolean
language sql stable security definer set search_path = '' as $$
  select not exists (select 1 from public.notices_off where organization_id = p_org and kind = p_kind)
$$;

create function public.set_notice(p_org uuid, p_kind text, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if p_on is null then raise exception 'Escolha ligar ou desligar.'; end if;
  if p_on then delete from public.notices_off where organization_id = p_org and kind = p_kind;
  else insert into public.notices_off (organization_id, kind) values (p_org, p_kind) on conflict do nothing; end if;
end $$;

-- ---------------------------------------------------------------- os avisos que já existiam passam a respeitar a escolha
create or replace function public.claim_ark_reminders()
returns table (endpoint text, p256dh text, auth text, kind text, ark_name text, ark_slug text, starts_at time, tomorrow boolean, visitors integer, prayers integer, registered boolean)
language sql volatile security definer set search_path = '' as $$
  with leaders as (
    select distinct k.id as ark_id, k.organization_id, k.weekday, coalesce(k.starts_at < '12:00', false) as morning, g.user_id, app.org_today(k.organization_id) as today
    from public.arks k join public.access_grants g on g.ark_id = k.id and g.level = 'lider_arca' and g.revoked_at is null
    where k.is_active and k.weekday is not null and exists (select 1 from public.push_devices d where d.user_id = g.user_id)
  ), moments as (
    select l.*, 'antes' as kind, l.today + l.morning::integer as on_date from leaders l
    union all
    select l.*, 'depois', l.today - 1 from leaders l
  ), due as (
    select m.*, mt.id as meeting_id,
      case m.kind
        when 'antes' then (select count(*) from public.ark_people ap join public.people p on p.id = ap.person_id where ap.ark_id = m.ark_id and p.kind = 'visitante' and p.is_active)
        else (select count(*) from public.ark_attendance a where a.meeting_id = mt.id and a.present and a.visitor)
      end::integer as visitors
    from moments m left join public.ark_meetings mt on mt.ark_id = m.ark_id and mt.on_date = m.on_date
    where extract(dow from m.on_date) = m.weekday
  ), claimed as (
    insert into public.ark_reminders (ark_id, user_id, kind, on_date)
    select d.ark_id, d.user_id, d.kind, d.on_date from due d
    where (d.kind = 'antes' or d.meeting_id is null or d.visitors > 0) and app.notice_on(d.organization_id, 'arca_' || d.kind)
    on conflict do nothing
    returning ark_reminders.ark_id, ark_reminders.user_id, ark_reminders.kind
  )
  select v.endpoint, v.p256dh, v.auth, d.kind, k.name, k.slug, k.starts_at, d.on_date > d.today, d.visitors,
    (select count(*)::integer from public.prayer_requests r where r.ark_id = d.ark_id and r.answered_at is null),
    d.meeting_id is not null
  from claimed c join due d using (ark_id, user_id, kind)
  join public.arks k on k.id = d.ark_id
  join public.push_devices v on v.user_id = d.user_id
$$;

create or replace function public.claim_visitor_reminders() returns table (endpoint text, p256dh text, auth text, mine integer, unassigned integer)
language sql volatile security definer set search_path = '' as $$
  with late as (
    select j.organization_id, j.owner_id, app.org_today(j.organization_id) as today from public.visitor_journeys j
    where app.notice_on(j.organization_id, 'visitante_prazo') and j.closed_at is null and j.due_on <= app.org_today(j.organization_id)
  ), counts as (
    select l.owner_id as user_id, l.today, 1 as mine, 0 as unassigned from late l
      where exists (select 1 from public.access_grants g where g.user_id = l.owner_id and g.organization_id = l.organization_id and g.revoked_at is null)
        or exists (select 1 from public.memberships m where m.user_id = l.owner_id and m.organization_id = l.organization_id and m.is_active and m.role = 'admin')
    union all
    select m.user_id, l.today, 0, 1 from late l join app.visitor_managers() m on m.organization_id = l.organization_id where l.owner_id is null
  ), due as (
    select c.user_id, max(c.today) as today, sum(c.mine)::integer as mine, sum(c.unassigned)::integer as unassigned from counts c
    where exists (select 1 from public.push_devices d where d.user_id = c.user_id) group by c.user_id
  ), claimed as (
    insert into public.visitor_reminders (user_id, on_date) select d.user_id, d.today from due d on conflict do nothing returning visitor_reminders.user_id
  )
  select v.endpoint, v.p256dh, v.auth, d.mine, d.unassigned
  from claimed c join due d using (user_id) join public.push_devices v on v.user_id = d.user_id
$$;

create or replace function public.claim_roster_reminders()
returns table (endpoint text, p256dh text, auth text, kind text, token uuid, sector text, roles text, starts_at time, pending boolean)
language sql volatile security definer set search_path = '' as $$
  with due as (
    select r.id as roster_id, rp.person_id, r.on_date, s.name as sector, r.starts_at,
      case r.on_date - app.org_today(r.organization_id) when 1 then 'vespera' else 'responder' end as kind,
      (array_agg(rp.token order by (rp.status = 'pendente') desc, d.sort, d.id))[1] as token,
      string_agg(d.name, ', ' order by d.sort, d.id) as roles, bool_or(rp.status = 'pendente') as pending
    from public.rosters r
    join public.roster_people rp on rp.roster_id = r.id and rp.status <> 'recusado'
    join public.duty_roles d on d.id = rp.role_id
    join public.sectors s on s.id = r.sector_id
    join public.people p on p.id = rp.person_id and p.is_active
    where r.on_date - app.org_today(r.organization_id) in (1, 3) and app.notice_on(r.organization_id, 'escala_servir')
      and exists (select 1 from public.roster_devices v where v.person_id = rp.person_id)
    group by r.id, rp.person_id, s.name
  ), claimed as (
    insert into public.roster_reminders (roster_id, person_id, kind, on_date)
    select u.roster_id, u.person_id, u.kind, u.on_date from due u where u.kind = 'vespera' or u.pending
    on conflict do nothing
    returning roster_reminders.roster_id, roster_reminders.person_id
  )
  select v.endpoint, v.p256dh, v.auth, u.kind, u.token, u.sector, u.roles, u.starts_at, u.pending
  from claimed c join due u using (roster_id, person_id) join public.roster_devices v on v.person_id = u.person_id
$$;

create or replace function public.roster_leader_devices(p_token uuid)
returns table (endpoint text, p256dh text, auth text, roster_id uuid, sector text, role text, on_date date)
language sql stable security definer set search_path = '' as $$
  select v.endpoint, v.p256dh, v.auth, r.id, s.name, d.name, r.on_date
  from public.roster_people rp
  join public.rosters r on r.id = rp.roster_id
  join public.sectors s on s.id = r.sector_id
  join public.duty_roles d on d.id = rp.role_id
  cross join lateral public.push_devices_of_sector(r.sector_id) v
  where rp.token = p_token and rp.status = 'recusado' and app.notice_on(r.organization_id, 'escala_recusa')
$$;

create or replace function public.visitor_manager_devices() returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select distinct d.endpoint, d.p256dh, d.auth from public.push_devices d join app.visitor_managers() m on m.user_id = d.user_id
  where app.notice_on(m.organization_id, 'visitante_novo')
$$;

-- ---------------------------------------------------------------- avisos na hora
create function public.sector_notice_devices(p_sector uuid, p_kind text) returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select v.* from public.sectors s cross join lateral public.push_devices_of_sector(s.id) v
  where s.id = p_sector and app.notice_on(s.organization_id, p_kind)
$$;

-- Equipe do Ensinai, quando alguém se inscreve pelo site.
create function public.course_notice_devices(p_slug text) returns table (id uuid, title text, endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select c.id, c.title, v.endpoint, v.p256dh, v.auth
  from public.courses c join public.sectors s on s.organization_id = c.organization_id and s.slug = 'ensinai'
  cross join lateral public.sector_notice_devices(s.id, 'ensinai_inscricao') v
  where c.slug = p_slug and c.organization_id = (select o.id from public.organizations o order by o.created_at limit 1)
$$;

-- Quem acabou de receber um visitante para cuidar.
create function public.journey_owner_devices(p_id uuid) returns table (user_id uuid, endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select d.user_id, d.endpoint, d.p256dh, d.auth
  from public.visitor_journeys j join public.push_devices d on d.user_id = j.owner_id
  where j.id = p_id and j.closed_at is null and app.notice_on(j.organization_id, 'visitante_responsavel')
$$;

-- ---------------------------------------------------------------- avisos da manhã
create table public.daily_notices (
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null,
  ref text not null default '',                              -- a escala ou o evento, quando há
  on_date date not null,
  primary key (user_id, kind, ref, on_date)
);
alter table public.daily_notices enable row level security;
revoke all on public.daily_notices from anon, authenticated;

-- Uma linha por celular, já marcada como enviada. Só quantidades: o aviso aparece com o celular bloqueado.
create function public.claim_daily_notices()
returns table (endpoint text, p256dh text, auth text, kind text, ref text, label text, total integer, extra integer)
language sql volatile security definer set search_path = '' as $$
  with orgs as (
    select o.id, o.timezone, app.org_today(o.id) as today from public.organizations o
  ), overseers as (
    select m.organization_id, m.user_id from public.memberships m where m.is_active and m.role = 'admin'
    union
    select g.organization_id, g.user_id from public.access_grants g where g.revoked_at is null and g.level = 'pastor'
  ), due as (
    -- dois dias antes, a escala ainda tem gente sem responder
    select o.id as organization_id, o.today, g.user_id, 'escala_pendente' as kind, r.id::text as ref, s.name as label, w.waiting as total, 0 as extra
    from orgs o join public.rosters r on r.organization_id = o.id and r.on_date = o.today + 2
    join public.sectors s on s.id = r.sector_id
    join public.access_grants g on g.sector_id = s.id and g.level = 'lider_setor' and g.revoked_at is null
    cross join lateral (select count(distinct rp.person_id)::integer as waiting from public.roster_people rp where rp.roster_id = r.id and rp.status = 'pendente') w
    where w.waiting > 0
    union all
    -- amanhã tem evento: o setor que recebe ou, sem setor, quem cuida da igreja
    select o.id, o.today, u.user_id, 'evento_vespera', e.id::text, e.title,
      (select coalesce(sum(x.people), 0)::integer from public.event_registrations x where x.event_id = e.id), e.registration::integer
    from orgs o join public.events e on e.organization_id = o.id and e.status = 'publicado' and (e.starts_at at time zone o.timezone)::date = o.today + 1
    cross join lateral (
      select g.user_id from public.access_grants g where g.sector_id = e.sector_id and g.level = 'lider_setor' and g.revoked_at is null
      union
      select v.user_id from overseers v where v.organization_id = o.id and e.sector_id is null
    ) u
    union all
    -- segunda-feira: arcas que não registraram encontro nos últimos sete dias
    select o.id, o.today, u.user_id, 'arcas_semana', '', '', k.silent, k.active
    from orgs o cross join lateral (
      select count(*)::integer as active,
        (count(*) filter (where not exists (select 1 from public.ark_meetings mt where mt.ark_id = a.id and mt.on_date between o.today - 7 and o.today - 1)))::integer as silent
      from public.arks a where a.organization_id = o.id and a.is_active
        and exists (select 1 from public.access_grants g where g.ark_id = a.id and g.level = 'lider_arca' and g.revoked_at is null)
    ) k
    join lateral (
      select v.user_id from overseers v where v.organization_id = o.id
      union
      select g.user_id from public.access_grants g where g.organization_id = o.id and g.level = 'supervisor_arcas' and g.revoked_at is null
    ) u on true
    where extract(dow from o.today) = 1 and k.silent > 0
    union all
    -- contas a pagar que vencem hoje ou amanhã; as vencidas entram junto e, sozinhas, só às segundas
    select o.id, o.today, m.user_id, 'contas_vencer', '', '', b.soon, b.late
    from orgs o cross join lateral (
      select (count(*) filter (where x.due_date >= o.today))::integer as soon, (count(*) filter (where x.due_date < o.today))::integer as late
      from public.bills x where x.organization_id = o.id and x.kind = 'pagar' and x.status = 'aberta' and x.due_date <= o.today + 1
    ) b
    join public.memberships m on m.organization_id = o.id and m.is_active and m.role in ('admin', 'tesoureiro')
    where b.soon > 0 or (b.late > 0 and extract(dow from o.today) = 1)
    union all
    select o.id, o.today, m.user_id, 'despesa_aprovar', '', '', b.waiting, 0
    from orgs o cross join lateral (
      select count(*)::integer as waiting from public.bills x where x.organization_id = o.id and x.status = 'aberta' and x.approval_status = 'pendente'
    ) b
    join public.memberships m on m.organization_id = o.id and m.is_active and m.role = any (app.roles_approve())
    where b.waiting > 0
  ), claimed as (
    insert into public.daily_notices (user_id, kind, ref, on_date)
    select d.user_id, d.kind, d.ref, d.today from due d
    where app.notice_on(d.organization_id, d.kind) and exists (select 1 from public.push_devices v where v.user_id = d.user_id)
    on conflict do nothing
    returning daily_notices.user_id, daily_notices.kind, daily_notices.ref
  )
  select v.endpoint, v.p256dh, v.auth, d.kind, d.ref, d.label, d.total, d.extra
  from claimed c join due d using (user_id, kind, ref) join public.push_devices v on v.user_id = d.user_id
$$;

revoke execute on function app.notice_on(uuid, text), public.set_notice(uuid, text, boolean), public.sector_notice_devices(uuid, text),
  public.course_notice_devices(text), public.journey_owner_devices(uuid), public.claim_daily_notices() from public, anon, authenticated;
grant execute on function public.set_notice(uuid, text, boolean) to authenticated;
grant execute on function public.sector_notice_devices(uuid, text), public.course_notice_devices(text), public.journey_owner_devices(uuid),
  public.claim_daily_notices() to service_role;

-- ====================================================================
-- migrations/20261228003100_inscricao_por_pessoa.sql
-- ====================================================================
-- Eventos: cada pessoa tem a própria inscrição, com nome, telefone, cidade e documento, e o próprio ingresso.
-- Quem inscreve a família faz tudo de uma vez: as inscrições ficam ligadas por group_id, que também é o link com todos os ingressos.

alter table public.event_registrations
  add column group_id uuid not null default gen_random_uuid(),
  add column city text check (length(city) between 2 and 80),
  add column document_type text check (document_type in ('cpf', 'rg')),
  add column document text check (document ~ '^[0-9A-Z]{4,15}$'),
  add column email text check (length(email) <= 254 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  add column emailed_at timestamptz,
  add constraint event_registrations_document check ((document is null) = (document_type is null));
create index event_registrations_group_idx on public.event_registrations (group_id);
-- O documento diz quem é a pessoa. Na mesma casa, o telefone e o primeiro nome podem repetir.
drop index public.event_registrations_same_person;
create unique index event_registrations_document_unique on public.event_registrations (event_id, document_type, document);

-- Documento e e-mail não saem na leitura da tabela: só por event_people, conforme quem pede.
revoke select on public.event_registrations from authenticated;
grant select (id, organization_id, event_id, group_id, token, full_name, phone, people, first_visit, created_at, checked_in_at, checked_in_by, emailed_at)
  on public.event_registrations to authenticated;

create function app.valid_cpf(p text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare s integer; d integer;
begin
  if p !~ '^\d{11}$' or p ~ '^(\d)\1{10}$' then return false; end if;
  for n in 9..10 loop
    s := 0;
    for i in 1..n loop s := s + substr(p, i, 1)::integer * (n + 2 - i); end loop;
    d := (s * 10) % 11 % 10;
    if d <> substr(p, n + 1, 1)::integer then return false; end if;
  end loop;
  return true;
end $$;

-- Quem recebe na porta vê só o fim do documento, para conferir. O número inteiro é de quem organiza.
create function public.event_people(p_event uuid) returns table (id uuid, city text, document_type text, document text, email text)
language sql stable security definer set search_path = '' as $$
  select r.id, r.city, r.document_type,
    case when app.oversees(e.organization_id) then r.document else '•••' || right(r.document, 3) end,
    case when app.oversees(e.organization_id) then r.email end
  from public.event_registrations r join public.events e on e.id = r.event_id
  where e.id = p_event and app.serves_event(e.organization_id, e.sector_id)
$$;

-- ---------------------------------------------------------------- inscrição pelo site
-- p_people: lista de {name, phone, city, document_type, document, first}. Devolve o link com todos os ingressos.
create function public.register_people(p_slug text, p_people jsonb, p_email text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  e public.events; v_group uuid := gen_random_uuid(); v_count integer; v_taken integer; x jsonb; n integer := 0; v_who text;
  v_name text; v_phone text; v_city text; v_type text; v_doc text;
  v_email text := lower(nullif(trim(coalesce(p_email, '')), ''));
begin
  if jsonb_typeof(p_people) is distinct from 'array' then raise exception 'Informe quem vai participar.'; end if;
  v_count := jsonb_array_length(p_people);
  if v_count not between 1 and 10 then raise exception 'Inscreva até 10 pessoas por vez.'; end if;
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para se inscrever.'; end if;
  if v_email is null or length(v_email) > 254 or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Confira o e-mail que vai receber os ingressos.'; end if;
  -- Trava o evento: duas inscrições ao mesmo tempo não passam do número de vagas.
  select * into e from public.events where slug = p_slug and status = 'publicado'
    and organization_id = (select id from public.organizations order by created_at limit 1) for update;
  if e.id is null or not e.registration or app.event_over(e) then raise exception 'As inscrições deste evento estão encerradas.'; end if;
  if (select count(*) from public.event_registrations where event_id = e.id and created_at > now() - interval '1 hour') >= 400
    or (select count(distinct group_id) from public.event_registrations where organization_id = e.organization_id and email = v_email and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Recebemos muitas inscrições agora. Tente de novo daqui a pouco.';
  end if;
  if e.capacity is not null then
    select coalesce(sum(people), 0) into v_taken from public.event_registrations where event_id = e.id;
    if v_taken >= e.capacity then raise exception 'As vagas acabaram.'; end if;
    if v_taken + v_count > e.capacity then
      raise exception '%', case when e.capacity - v_taken = 1 then 'Resta só 1 vaga.' else format('Restam só %s vagas.', e.capacity - v_taken) end;
    end if;
  end if;
  for x in select value from jsonb_array_elements(p_people) loop
    n := n + 1;
    v_who := case when v_count > 1 then format('Pessoa %s: ', n) else '' end;
    v_name := regexp_replace(trim(coalesce(x ->> 'name', '')), '\s+', ' ', 'g');
    v_phone := regexp_replace(coalesce(x ->> 'phone', ''), '\D', '', 'g');
    v_city := regexp_replace(trim(coalesce(x ->> 'city', '')), '\s+', ' ', 'g');
    v_type := x ->> 'document_type';
    v_doc := regexp_replace(upper(coalesce(x ->> 'document', '')), '[^0-9A-Z]', '', 'g');
    if length(v_name) not between 5 and 120 or v_name !~ '\S \S' then raise exception '%escreva o nome e o sobrenome.', v_who; end if;
    if v_phone !~ '^\d{10,13}$' then raise exception '%confira o telefone, com o DDD.', v_who; end if;
    if length(v_city) not between 2 and 80 then raise exception '%escreva a cidade.', v_who; end if;
    if v_type is null or v_type not in ('cpf', 'rg') then raise exception '%escolha CPF ou RG.', v_who; end if;
    if v_type = 'cpf' and not app.valid_cpf(v_doc) then raise exception '%confira o número do CPF.', v_who; end if;
    if v_type = 'rg' and v_doc !~ '^[0-9A-Z]{4,15}$' then raise exception '%confira o número do RG.', v_who; end if;
    if exists (select 1 from public.event_registrations where event_id = e.id and document_type = v_type and document = v_doc) then
      raise exception '%este documento já está inscrito neste evento.', v_who;
    end if;
    insert into public.event_registrations (organization_id, event_id, group_id, full_name, phone, city, document_type, document, email, first_visit)
    values (e.organization_id, e.id, v_group, v_name, v_phone, v_city, v_type, v_doc, v_email, coalesce((x ->> 'first')::boolean, false));
  end loop;
  return v_group;
end $$;

-- O link do grupo mostra todos os ingressos; o de uma pessoa, só o dela.
create function public.event_tickets(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'event', (select app.public_event(e) from public.events e where e.id = (array_agg(r.event_id))[1]),
    'emailed', bool_and(r.emailed_at is not null),
    'tickets', jsonb_agg(jsonb_build_object('id', r.id, 'token', r.token, 'name', r.full_name, 'people', r.people, 'arrived', r.checked_in_at is not null) order by r.created_at, r.full_name))
  from public.event_registrations r where r.group_id = p_token or r.token = p_token
  having count(*) > 0
$$;

create function public.tickets_email(p_group uuid) returns text
language sql stable security definer set search_path = '' as $$
  select email from public.event_registrations where group_id = p_group and email is not null limit 1
$$;
create function public.mark_tickets_emailed(p_group uuid) returns void
language sql security definer set search_path = '' as $$
  update public.event_registrations set emailed_at = now() where group_id = p_group
$$;

-- ---------------------------------------------------------------- apagar
-- Apaga o evento e, junto, as inscrições. A tela avisa quantas são antes.
create or replace function public.delete_event(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.events where id = p_id for update;
  if v_org is null or not app.oversees(v_org) then
    raise exception 'Só administradores e pastores organizam os eventos.' using errcode = '42501';
  end if;
  delete from public.events where id = p_id;
end $$;

create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    when p_table = 'sector_referrals' then p_row - 'note' - 'person_id'
    when p_table = 'event_registrations' then p_row - 'token' - 'group_id' - 'full_name' - 'phone' - 'email' - 'city' - 'document' - 'document_type'
    when p_table = 'kids' then p_row - 'full_name' - 'birth_date' - 'care' - 'guardian_name' - 'guardian_phone' - 'pickup'
    when p_table = 'kid_checkins' then p_row - 'code' - 'out_note'
    when p_table = 'students' then p_row - 'token' - 'full_name' - 'phone'
    else p_row
  end
$$;

revoke execute on function app.valid_cpf(text), public.event_people(uuid), public.register_people(text, jsonb, text, boolean), public.event_tickets(uuid),
  public.tickets_email(uuid), public.mark_tickets_emailed(uuid) from public, anon, authenticated;
grant execute on function public.event_people(uuid) to authenticated;
grant execute on function public.register_people(text, jsonb, text, boolean), public.event_tickets(uuid), public.tickets_email(uuid), public.mark_tickets_emailed(uuid) to service_role;

-- ====================================================================
-- migrations/20261228003200_kids_familia.sql
-- ====================================================================
-- Kids: a família acompanha pelo celular. Cada criança ganha um número no dia, os pais recebem aviso na entrada, na saída e
-- quando a sala chama, e um telão pode mostrar o número chamado.
-- A família é quem divide o WhatsApp do responsável. O link dela é a chave: abre sem login e serve para o pai e a mãe.

create table public.kid_families (
  organization_id uuid not null references public.organizations (id) on delete cascade,
  guardian_phone text not null,
  token uuid not null unique default gen_random_uuid(),
  created_at timestamptz not null default now(),
  primary key (organization_id, guardian_phone)
);
create table public.kid_devices (
  id uuid primary key default gen_random_uuid(),
  family uuid not null references public.kid_families (token) on delete cascade,
  -- Só os serviços de aviso dos navegadores, como em push_devices.
  endpoint text not null check (
    length(endpoint) <= 1000
    and endpoint ~ '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/'
  ),
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{80,100}$'),
  auth text not null check (auth ~ '^[A-Za-z0-9_-]{16,40}$'),
  created_at timestamptz not null default now(),
  unique (family, endpoint)
);
create index kid_devices_endpoint_idx on public.kid_devices (endpoint);
create table public.kid_screens (
  organization_id uuid primary key references public.organizations (id) on delete cascade,
  token uuid not null unique default gen_random_uuid()
);
alter table public.kid_families enable row level security;
alter table public.kid_devices enable row level security;
alter table public.kid_screens enable row level security;
revoke all on public.kid_families, public.kid_devices, public.kid_screens from anon, authenticated;

alter table public.kid_checkins add column number smallint check (number > 0), add column called_at timestamptz;
grant select (number, called_at) on public.kid_checkins to authenticated;

-- A família nasce com a criança e some quando ninguém mais usa aquele telefone, junto com os celulares.
create function app.kid_family_sync() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op <> 'DELETE' then
    insert into public.kid_families (organization_id, guardian_phone) values (new.organization_id, new.guardian_phone) on conflict do nothing;
  end if;
  if tg_op <> 'INSERT' and not exists (select 1 from public.kids where organization_id = old.organization_id and guardian_phone = old.guardian_phone) then
    delete from public.kid_families where organization_id = old.organization_id and guardian_phone = old.guardian_phone;
  end if;
  return null;
end $$;
create trigger kid_family_sync after insert or delete or update of guardian_phone on public.kids for each row execute function app.kid_family_sync();
insert into public.kid_families (organization_id, guardian_phone) select distinct organization_id, guardian_phone from public.kids;

-- ---------------------------------------------------------------- equipe
-- Entrada com o número do dia. Devolve o que a equipe entrega à família.
create function public.kid_enter(p_kid uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_code text := public.kid_check_in(p_kid); c public.kid_checkins; v_token uuid; -- confere a permissão e trava a fila
begin
  select * into c from public.kid_checkins where kid_id = p_kid and out_at is null;
  update public.kid_checkins set number = 1 + (select coalesce(max(number), 0) from public.kid_checkins where organization_id = c.organization_id and on_date = c.on_date)
  where id = c.id returning * into c;
  select f.token into v_token from public.kids k join public.kid_families f on f.organization_id = k.organization_id and f.guardian_phone = k.guardian_phone where k.id = p_kid;
  return jsonb_build_object('id', c.id, 'code', v_code, 'number', c.number, 'family', v_token);
end $$;

-- Chama o responsável: o número aparece no telão por dez minutos.
create function public.kid_call(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.kid_checkins;
begin
  select * into c from public.kid_checkins where id = p_id for update;
  if c.id is null or not app.serves_kids(c.organization_id) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
  if c.out_at is not null then raise exception 'A criança já saiu.'; end if;
  update public.kid_checkins set called_at = now() where id = p_id;
end $$;

-- O link de cada criança e se a família já ativou os avisos.
create function public.kid_links(p_org uuid) returns table (kid_id uuid, family uuid, notified boolean)
language sql stable security definer set search_path = '' as $$
  select k.id, f.token, exists (select 1 from public.kid_devices d where d.family = f.token)
  from public.kids k join public.kid_families f on f.organization_id = k.organization_id and f.guardian_phone = k.guardian_phone
  where k.organization_id = p_org and app.serves_kids(p_org)
$$;

create function public.kid_screen_link(p_org uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not app.serves_kids(p_org) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
  insert into public.kid_screens (organization_id) values (p_org) on conflict do nothing;
  select token into v from public.kid_screens where organization_id = p_org;
  return v;
end $$;

-- ---------------------------------------------------------------- páginas sem login (só o servidor chama)
-- Só o primeiro nome. O código aparece aqui porque o link é do responsável, e só enquanto a criança está na sala.
create function public.kid_family(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('guardian', split_part((array_agg(k.guardian_name order by k.created_at desc))[1], ' ', 1),
    'kids', jsonb_agg(jsonb_build_object('name', split_part(k.full_name, ' ', 1), 'number', c.number, 'in_at', c.in_at, 'out_at', c.out_at,
      'code', case when c.out_at is null then c.code end, 'called', c.out_at is null and c.called_at > now() - interval '10 minutes') order by k.birth_date, k.full_name))
  from public.kid_families f join public.kids k on k.organization_id = f.organization_id and k.guardian_phone = f.guardian_phone
  left join lateral (
    select x.* from public.kid_checkins x where x.kid_id = k.id and x.on_date = app.org_today(k.organization_id) order by x.in_at desc limit 1
  ) c on true
  where f.token = p_token having count(*) > 0
$$;

-- O telão mostra só números, para qualquer um na igreja ver.
create function public.kid_screen(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('numbers', coalesce((
    select jsonb_agg(c.number order by c.called_at desc) from public.kid_checkins c
    where c.organization_id = s.organization_id and c.out_at is null and c.number is not null and c.called_at > now() - interval '10 minutes'), '[]'))
  from public.kid_screens s where s.token = p_token
$$;

create function public.save_kid_device(p_token uuid, p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.kid_families where token = p_token) then raise exception 'Este link não vale mais. Peça outro à equipe do Kids.'; end if;
  insert into public.kid_devices (family, endpoint, p256dh, auth) values (p_token, p_endpoint, p_p256dh, p_auth)
  on conflict (family, endpoint) do update set p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
  delete from public.kid_devices where family = p_token
    and id not in (select id from public.kid_devices where family = p_token order by created_at desc, id limit 5);
end $$;
create function public.has_kid_device(p_token uuid, p_endpoint text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.kid_devices where family = p_token and endpoint = p_endpoint)
$$;
create function public.remove_kid_device(p_token uuid, p_endpoint text) returns void
language sql security definer set search_path = '' as $$ delete from public.kid_devices where family = p_token and endpoint = p_endpoint $$;

create function public.kid_devices_of(p_checkin uuid) returns table (endpoint text, p256dh text, auth text, family uuid, number smallint)
language sql stable security definer set search_path = '' as $$
  select d.endpoint, d.p256dh, d.auth, f.token, c.number
  from public.kid_checkins c join public.kids k on k.id = c.kid_id
  join public.kid_families f on f.organization_id = k.organization_id and f.guardian_phone = k.guardian_phone
  join public.kid_devices d on d.family = f.token where c.id = p_checkin
$$;

create or replace function public.drop_push_device(p_endpoint text) returns void
language sql security definer set search_path = '' as $$
  delete from public.push_devices where endpoint = p_endpoint;
  delete from public.roster_devices where endpoint = p_endpoint;
  delete from public.kid_devices where endpoint = p_endpoint;
$$;

revoke execute on function app.kid_family_sync(), public.kid_enter(uuid), public.kid_call(uuid), public.kid_links(uuid), public.kid_screen_link(uuid),
  public.kid_family(uuid), public.kid_screen(uuid), public.save_kid_device(uuid, text, text, text), public.has_kid_device(uuid, text),
  public.remove_kid_device(uuid, text), public.kid_devices_of(uuid) from public, anon, authenticated;
grant execute on function public.kid_enter(uuid), public.kid_call(uuid), public.kid_links(uuid), public.kid_screen_link(uuid) to authenticated;
grant execute on function public.kid_family(uuid), public.kid_screen(uuid), public.save_kid_device(uuid, text, text, text), public.has_kid_device(uuid, text),
  public.remove_kid_device(uuid, text), public.kid_devices_of(uuid) to service_role;

-- ====================================================================
-- migrations/20261228003300_excluir.sql
-- ====================================================================
-- Excluir: o que foi cadastrado por engano sai do sistema.
-- Arca e setor só saem depois de desativados. No financeiro, só sai o cadastro que nunca foi usado:
-- lançamentos continuam sendo estornados, nunca apagados.
create function public.delete_item(p_type text, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_active boolean; v_table text; v_roles public.member_role[] := app.roles_manage();
begin
  if p_type = 'arca' then select organization_id, is_active into v_org, v_active from public.arks where id = p_id for update;
  elsif p_type = 'setor' then select organization_id, is_active into v_org, v_active from public.sectors where id = p_id for update;
  elsif p_type = 'visitante' then select organization_id into v_org from public.visitor_journeys where id = p_id for update;
  elsif p_type = 'encaminhamento' then select organization_id into v_org from public.sector_referrals where id = p_id for update;
  elsif p_type = 'entrada_kids' then select organization_id into v_org from public.kid_checkins where id = p_id for update;
  else
    v_table := case when p_type in ('categories', 'ministries', 'projects', 'funds', 'cost_centers', 'payment_methods', 'contacts', 'donors', 'financial_accounts') then p_type end;
    if v_table is null then raise exception 'Cadastro inválido.'; end if;
    execute format('select organization_id from public.%I where id = $1 for update', v_table) into v_org using p_id;
  end if;

  -- Quem não pode ver o cadastro recebe a mesma resposta de quem procura um que não existe.
  if v_org is null or not coalesce(app.in_church(v_org) or app.is_member(v_org), false) then raise exception 'Cadastro não encontrado.'; end if;

  if p_type in ('arca', 'setor') then
    perform app.require(v_org, array['admin']::public.member_role[]);
    if v_active then raise exception 'Desative antes de excluir.'; end if;
    delete from public.access_grants where organization_id = v_org and p_id = case p_type when 'arca' then ark_id else sector_id end;
    if p_type = 'arca' then
      update public.visitor_journeys set ark_id = null where organization_id = v_org and ark_id = p_id;
      delete from public.arks where id = p_id;
    else
      update public.events set sector_id = null where organization_id = v_org and sector_id = p_id;
      delete from public.sectors where id = p_id;
    end if;
  elsif p_type = 'visitante' then
    if not app.manages_visitors(v_org) then raise exception 'Só quem organiza os visitantes pode excluir.' using errcode = '42501'; end if;
    delete from public.visitor_journeys where id = p_id;
  elsif p_type = 'encaminhamento' then
    if not coalesce(app.leads_sector((select sector_id from public.sector_referrals where id = p_id)), false) then
      raise exception 'Você não cuida deste setor.' using errcode = '42501';
    end if;
    delete from public.sector_referrals where id = p_id;
  elsif p_type = 'entrada_kids' then
    if not app.serves_kids(v_org) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
    delete from public.kid_checkins where id = p_id;
  else
    if v_table = 'contacts' then v_roles := app.roles_operate(); end if;
    perform app.require(v_org, v_roles);
    begin
      if v_table = 'categories' then delete from public.ledger_accounts where category_id = p_id;
      elsif v_table = 'financial_accounts' then delete from public.ledger_accounts where financial_account_id = p_id; end if;
      execute format('delete from public.%I where id = $1', v_table) using p_id;
    exception when foreign_key_violation then
      raise exception 'Este cadastro já foi usado e faz parte do histórico. Desative em vez de excluir.';
    end;
  end if;
end $$;

revoke execute on function public.delete_item(text, uuid) from public, anon;
grant execute on function public.delete_item(text, uuid) to authenticated;

-- ====================================================================
-- migrations/20261228003400_dados_da_igreja.sql
-- ====================================================================
-- Dados da igreja que aparecem nas páginas, nos e-mails e nas mensagens: contato, cor e textos prontos.
-- Quem muda continua sendo o administrador, pela regra que a tabela já tem. O logo usa o bucket "identidade".
alter table public.organizations
  add column phone text check (phone ~ '^\d{10,13}$'),
  add column address text check (length(address) <= 200),
  add column brand_color text check (brand_color ~ '^#[0-9a-f]{6}$'),
  add column messages jsonb not null default '{}'::jsonb check (jsonb_typeof(messages) = 'object' and length(messages::text) <= 20000);

-- ====================================================================
-- migrations/20261228003500_mudar_nivel.sql
-- ====================================================================
-- Mudar o nível de quem já tem acesso, em um passo só, inclusive para administrador.

-- O administrador agora escolhe quantas pessoas administram. Os gatilhos continuam no lugar, sem limite.
create or replace function app.limit_admins() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  return new;
end $$;

-- Troca um acesso por outro. p_grant é o acesso de líder que sai; sem ele, sai o perfil de administração ou do financeiro.
-- p_keep mantém também o acesso atual (ex.: o tesoureiro que passa a liderar uma arca).
create function public.change_access(
  p_org uuid, p_user uuid, p_grant uuid, p_level text,
  p_sector uuid default null, p_ark uuid default null, p_helper boolean default false, p_keep boolean default false
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_email text; v_name text; v_role public.member_role; v_finance boolean := p_level in ('admin', 'tesoureiro', 'operador', 'aprovador', 'auditor', 'lideranca');
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  -- Quem pede continua administrador: assim a igreja nunca fica sem nenhum.
  if p_user = auth.uid() then
    raise exception 'Você não pode mudar o seu próprio nível. Peça a outro administrador.' using errcode = '42501';
  end if;
  perform 1 from public.organizations where id = p_org for update;
  select lower(email) into v_email from auth.users where id = p_user;

  if p_grant is not null then
    perform 1 from public.access_grants where id = p_grant and organization_id = p_org and user_id = p_user and revoked_at is null;
    if not found then raise exception 'Este acesso não existe mais. Atualize a página.'; end if;
    if not p_keep then update public.access_grants set revoked_at = now() where id = p_grant; end if;
  else
    select role into v_role from public.memberships where organization_id = p_org and user_id = p_user and is_active;
    if v_role is null and not exists (
      select 1 from public.invitations where organization_id = p_org and email = v_email and accepted_at is null and revoked_at is null) then
      raise exception 'Este acesso não existe mais. Atualize a página.';
    end if;
    if v_role::text = p_level then raise exception 'Esta pessoa já tem este nível.'; end if;
    if not v_finance and not p_keep then
      update public.memberships set is_active = false where organization_id = p_org and user_id = p_user;
    end if;
  end if;

  -- Um convite ainda aberto voltaria a pôr o perfil antigo no próximo login.
  if v_finance or (p_grant is null and not p_keep) then
    update public.invitations set revoked_at = now()
    where organization_id = p_org and email = v_email and accepted_at is null and revoked_at is null;
  end if;

  if v_finance then
    insert into public.memberships (organization_id, user_id, role, created_by)
    values (p_org, p_user, p_level::public.member_role, auth.uid())
    on conflict (organization_id, user_id) do update set role = excluded.role, is_active = true;
  else
    select coalesce(nullif(trim(full_name), ''), v_email) into v_name from public.profiles where id = p_user;
    perform public.grant_access(p_org, p_user, coalesce(v_name, v_email), null, p_level, p_sector, p_ark, p_helper);
  end if;
end $$;
revoke all on function public.change_access(uuid, uuid, uuid, text, uuid, uuid, boolean, boolean) from public, anon;
grant execute on function public.change_access(uuid, uuid, uuid, text, uuid, uuid, boolean, boolean) to authenticated;

-- ====================================================================
-- migrations/20261228003600_melhorias.sql
-- ====================================================================
-- Proclamai360: importar pessoas por planilha, relatório do mês para os pastores, aviso de erro ao administrador,
-- troca de escala pelo link, validade dos documentos dos eventos, resumo do extrato e busca única.

-- Sem acento e em minúsculas, para comparar nomes escritos de jeitos diferentes.
create function app.plain(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(trim(translate(lower(coalesce(p, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn')), '\s+', ' ', 'g')
$$;

create function app.short_name(p text) returns text
language sql immutable set search_path = '' as $$
  select case when trim(p) ~ '\s' then regexp_replace(trim(p), '^(\S+)\s.*?(\S+)$', '\1 \2') else trim(p) end
$$;

create function app.has_words(p_text text, p_words text[]) returns boolean
language sql immutable set search_path = '' as $$
  select not exists (select 1 from unnest(p_words) w where position(w in app.plain(p_text)) = 0)
$$;

-- ---------------------------------------------------------------- importar pessoas por planilha
-- Como reconhecemos a mesma pessoa: o nome inteiro, ou o primeiro nome com o mesmo telefone ou e-mail (famílias dividem os dois).
create function app.person_keys(p_name text, p_phone text, p_email text) returns text[]
language sql immutable set search_path = '' as $$
  select array_remove(array[
    'n:' || app.plain(p_name),
    't:' || right(nullif(p_phone, ''), 8) || ':' || split_part(app.plain(p_name), ' ', 1),
    'e:' || nullif(p_email, '') || ':' || split_part(app.plain(p_name), ' ', 1)], null)
$$;

-- p_people: lista de {name, phone, email, birth, kind, guardian_name, guardian_phone, sector, ark}.
-- Com p_save falso só confere. Nos dois casos devolve a situação de cada linha: nova, repetida ou problema.
create function public.import_people(p_org uuid, p_people jsonb, p_consent boolean, p_save boolean)
returns table (line integer, status text, reason text)
language plpgsql volatile security definer set search_path = '' as $$
declare
  x jsonb; v_keys text[]; v_mine text[]; v_name text; v_phone text; v_email text; v_birth date; v_kind text;
  v_gname text; v_gphone text; v_sector uuid; v_ark uuid; v_id uuid; v_today date := app.org_today(p_org);
begin
  if not app.oversees(p_org) then raise exception 'Só administradores e pastores importam pessoas.' using errcode = '42501'; end if;
  if jsonb_typeof(p_people) is distinct from 'array' or jsonb_array_length(p_people) = 0 then raise exception 'A planilha está vazia.'; end if;
  if jsonb_array_length(p_people) > 1000 then raise exception 'Importe até 1.000 pessoas por vez.'; end if;
  if p_save and not coalesce(p_consent, false) then raise exception 'Confirme que as pessoas autorizaram o cadastro.'; end if;
  if p_save then perform pg_advisory_xact_lock(hashtext('import_people'), hashtext(p_org::text)); end if;
  select coalesce(array_agg(k), '{}') into v_keys
  from public.people p cross join lateral unnest(app.person_keys(p.full_name, p.phone, p.email)) k where p.organization_id = p_org;

  line := 0;
  for x in select value from jsonb_array_elements(p_people) loop
    line := line + 1; status := 'problema'; reason := null; v_birth := null;
    v_name := regexp_replace(trim(coalesce(x ->> 'name', '')), '\s+', ' ', 'g');
    v_phone := nullif(regexp_replace(coalesce(x ->> 'phone', ''), '\D', '', 'g'), '');
    v_email := nullif(lower(trim(coalesce(x ->> 'email', ''))), '');
    v_kind := coalesce(nullif(x ->> 'kind', ''), 'membro');
    v_gname := nullif(trim(coalesce(x ->> 'guardian_name', '')), '');
    v_gphone := nullif(regexp_replace(coalesce(x ->> 'guardian_phone', ''), '\D', '', 'g'), '');
    v_sector := nullif(x ->> 'sector', '')::uuid;
    v_ark := nullif(x ->> 'ark', '')::uuid;
    if coalesce(x ->> 'birth', '') ~ '^\d{4}-\d{2}-\d{2}$' then
      begin v_birth := (x ->> 'birth')::date; exception when others then v_birth := null; end;
    end if;
    if length(v_name) not between 2 and 120 then reason := 'Falta o nome.';
    elsif v_phone !~ '^\d{10,13}$' then reason := 'Confira o telefone, com o DDD.';
    elsif v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then reason := 'Confira o e-mail.';
    elsif coalesce(x ->> 'birth', '') <> '' and (v_birth is null or v_birth > v_today or v_birth <= '1900-01-01') then reason := 'Confira a data de nascimento.';
    elsif v_kind not in ('membro', 'congregado', 'visitante') then reason := 'O tipo precisa ser membro, congregado ou visitante.';
    elsif v_gphone !~ '^\d{10,13}$' then reason := 'Confira o telefone do responsável.';
    elsif v_birth > v_today - interval '12 years' and (v_gname is null or v_gphone is null) then reason := 'Criança precisa do nome e do telefone do responsável.';
    elsif v_sector is not null and not exists (select 1 from public.sectors s where s.id = v_sector and s.organization_id = p_org) then reason := 'Setor não encontrado.';
    elsif v_ark is not null and not exists (select 1 from public.arks a where a.id = v_ark and a.organization_id = p_org) then reason := 'Arca não encontrada.';
    else
      v_mine := app.person_keys(v_name, v_phone, v_email);
      if v_mine && v_keys then
        status := 'repetida'; reason := 'Já está no cadastro ou aparece antes na planilha.';
      else
        status := 'nova'; v_keys := v_keys || v_mine;
        if p_save then
          v_id := public.save_person(p_org, null, v_name, v_phone, v_email, v_birth, v_kind, v_gname, v_gphone, true, true, v_sector, null);
          if v_ark is not null then perform public.add_to_group(v_id, null, v_ark); end if;
        end if;
      end if;
    end if;
    return next;
  end loop;
end $$;

-- ---------------------------------------------------------------- relatório do mês
create function app.care_month(p_org uuid, p_start date) returns jsonb
language sql stable security definer set search_path = '' as $$
  with o as (select timezone as tz, p_start as a, (p_start + interval '1 month')::date as b from public.organizations where id = p_org),
  j as (select v.* from public.visitor_journeys v, o where v.organization_id = p_org and (v.created_at at time zone o.tz)::date >= o.a and (v.created_at at time zone o.tz)::date < o.b),
  m as (select x.* from public.ark_meetings x, o where x.organization_id = p_org and x.on_date >= o.a and x.on_date < o.b),
  t as (select a.* from public.ark_attendance a join m on m.id = a.meeting_id where a.present),
  r as (select rp.* from public.roster_people rp join public.rosters s on s.id = rp.roster_id, o where s.organization_id = p_org and s.on_date >= o.a and s.on_date < o.b),
  e as (select x.id from public.events x, o where x.organization_id = p_org and x.status = 'publicado' and (x.starts_at at time zone o.tz)::date >= o.a and (x.starts_at at time zone o.tz)::date < o.b),
  k as (select c.* from public.kid_checkins c, o where c.organization_id = p_org and c.on_date >= o.a and c.on_date < o.b)
  select jsonb_build_object(
    'visitors', (select count(*) from j),
    'contacted', (select count(*) from j where step <> 'boas_vindas'),
    'joined', (select count(*) from public.visitor_journeys v where v.organization_id = p_org and v.step = 'integrado' and (v.closed_at at time zone o.tz)::date >= o.a and (v.closed_at at time zone o.tz)::date < o.b),
    'meetings', (select count(*) from m),
    'presence', (select count(*) from t),
    'ark_visitors', (select count(*) from t where t.visitor) + (select coalesce(sum(m.extra_visitors), 0) from m),
    'prayers', (select count(*) from public.prayer_requests q where q.organization_id = p_org and (q.created_at at time zone o.tz)::date >= o.a and (q.created_at at time zone o.tz)::date < o.b),
    'answered', (select count(*) from public.prayer_requests q where q.organization_id = p_org and (q.answered_at at time zone o.tz)::date >= o.a and (q.answered_at at time zone o.tz)::date < o.b),
    'referrals', (select count(*) from public.sector_referrals q where q.organization_id = p_org and (q.created_at at time zone o.tz)::date >= o.a and (q.created_at at time zone o.tz)::date < o.b),
    'attended', (select count(*) from public.sector_referrals q where q.organization_id = p_org and q.status = 'concluido' and (q.closed_at at time zone o.tz)::date >= o.a and (q.closed_at at time zone o.tz)::date < o.b),
    'served', (select count(distinct person_id) from r where status = 'confirmado'),
    'refused', (select count(*) from r where status = 'recusado'),
    'events', (select count(*) from e),
    'registered', (select coalesce(sum(g.people), 0) from public.event_registrations g join e on e.id = g.event_id),
    'arrived', (select coalesce(sum(g.people), 0) from public.event_registrations g join e on e.id = g.event_id where g.checked_in_at is not null),
    'kids', (select count(distinct kid_id) from k),
    'kid_days', (select count(distinct on_date) from k))
  from o
$$;

create function public.pastor_report(p_org uuid, p_month date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a date := date_trunc('month', p_month)::date; b date := (date_trunc('month', p_month) + interval '1 month')::date;
begin
  if a is null or not app.oversees(p_org) then raise exception 'Só administradores e pastores veem este relatório.' using errcode = '42501'; end if;
  return jsonb_build_object(
    'now', app.care_month(p_org, a),
    'before', app.care_month(p_org, (a - interval '1 month')::date),
    'arks', (select coalesce(jsonb_agg(jsonb_build_object('name', k.name, 'slug', k.slug, 'color', k.color, 'people', s.people, 'meetings', s.meetings, 'presence', s.presence, 'visitors', s.visitors) order by k.sort, k.name), '[]')
      from public.arks k cross join lateral (
        select (select count(*) from public.ark_people p where p.ark_id = k.id) as people,
          (select count(*) from public.ark_meetings m where m.ark_id = k.id and m.on_date >= a and m.on_date < b) as meetings,
          (select count(*) from public.ark_meetings m join public.ark_attendance t on t.meeting_id = m.id and t.present where m.ark_id = k.id and m.on_date >= a and m.on_date < b) as presence,
          (select count(*) from public.ark_meetings m join public.ark_attendance t on t.meeting_id = m.id and t.present and t.visitor where m.ark_id = k.id and m.on_date >= a and m.on_date < b)
            + (select coalesce(sum(m.extra_visitors), 0) from public.ark_meetings m where m.ark_id = k.id and m.on_date >= a and m.on_date < b) as visitors) s
      where k.organization_id = p_org and k.is_active),
    -- não foi a nenhum encontro da arca no mês, com pelo menos dois encontros registrados
    'absent', (select coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'name', z.full_name, 'phone', z.phone, 'ark', z.ark, 'times', z.times) order by z.times desc, z.full_name), '[]')
      from (select p.id, p.full_name, p.phone, k.name as ark, count(*) as times
        from public.ark_attendance t join public.ark_meetings m on m.id = t.meeting_id and m.on_date >= a and m.on_date < b
        join public.people p on p.id = t.person_id and p.is_active and p.kind <> 'visitante'
        join public.arks k on k.id = m.ark_id and k.is_active
        join public.ark_people ap on ap.ark_id = k.id and ap.person_id = p.id
        where m.organization_id = p_org group by p.id, k.name having count(*) >= 2 and not bool_or(t.present)) z),
    'waiting', (select coalesce(jsonb_agg(jsonb_build_object('name', w.name, 'slug', w.slug, 'total', w.total) order by w.total desc, w.name), '[]')
      from (select s.name, s.slug, count(*) as total from public.sector_referrals r join public.sectors s on s.id = r.sector_id
        where r.organization_id = p_org and r.closed_at is null group by s.id) w));
end $$;

-- ---------------------------------------------------------------- aviso de erro ao administrador
-- Uma linha por lugar e tipo de erro. Nada do que a pessoa digitou é guardado.
create table public.system_errors (
  organization_id uuid not null references public.organizations (id) on delete cascade,
  id uuid primary key default gen_random_uuid(),
  place text not null check (length(place) between 1 and 200),
  kind text not null check (length(kind) between 1 and 80),
  times integer not null default 1,
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  notified_at timestamptz,
  resolved_at timestamptz,
  unique (organization_id, place, kind)
);
alter table public.system_errors enable row level security;
revoke all on public.system_errors from anon, authenticated;
grant select on public.system_errors to authenticated;
create policy system_errors_select on public.system_errors for select to authenticated using (app.is_admin(organization_id));

-- Registra o erro e devolve os celulares dos administradores, no máximo um aviso a cada seis horas.
create function public.report_error(p_place text, p_kind text) returns table (endpoint text, p256dh text, auth text)
language plpgsql volatile security definer set search_path = '' as $$
declare v_org uuid; v_id uuid;
begin
  select o.id into v_org from public.organizations o order by o.created_at limit 1;
  if v_org is null then return; end if;
  insert into public.system_errors as s (organization_id, place, kind)
  values (v_org, left(coalesce(nullif(p_place, ''), 'sistema'), 200), left(coalesce(nullif(p_kind, ''), 'erro'), 80))
  on conflict (organization_id, place, kind) do update set times = s.times + 1, last_at = now(), resolved_at = null
  returning s.id into v_id;
  perform pg_advisory_xact_lock(hashtext('report_error'));
  if exists (select 1 from public.system_errors s where s.organization_id = v_org and s.notified_at > now() - interval '6 hours') then return; end if;
  update public.system_errors set notified_at = now() where id = v_id;
  return query select d.endpoint, d.p256dh, d.auth from public.push_devices d
    join public.memberships m on m.user_id = d.user_id and m.organization_id = v_org and m.is_active and m.role = 'admin';
end $$;

create function public.resolve_errors(p_org uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  update public.system_errors set resolved_at = now() where organization_id = p_org and resolved_at is null;
end $$;

-- ---------------------------------------------------------------- troca de escala pelo link
-- Sem chave estrangeira: duas ligações com people deixariam ambígua a leitura da escala com o nome da pessoa.
alter table public.roster_people add column suggested_id uuid;

-- Quem do setor pode ir no lugar: não está na escala e não avisou que não pode no dia.
create function app.roster_free(p_roster uuid) returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.full_name from public.rosters r
  join public.sector_people sp on sp.sector_id = r.sector_id
  join public.people p on p.id = sp.person_id and p.is_active
  where r.id = p_roster
    and not exists (select 1 from public.roster_people x where x.roster_id = r.id and x.person_id = p.id)
    and not exists (select 1 from public.people_unavailable u where u.person_id = p.id and u.on_date = r.on_date)
$$;

-- Só abre para quem respondeu que não pode. Mostra o primeiro e o último nome.
create function public.roster_swap(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'suggested', (select app.short_name(p.full_name) from public.people p where p.id = rp.suggested_id),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', app.short_name(f.name)) order by f.name), '[]') from app.roster_free(r.id) f))
  from public.roster_people rp join public.rosters r on r.id = rp.roster_id
  where rp.token = p_token and rp.status = 'recusado' and r.on_date >= app.org_today(r.organization_id)
$$;

create function public.suggest_substitute(p_token uuid, p_person uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.roster_people rp set suggested_id = p_person
  from public.rosters r
  where r.id = rp.roster_id and rp.token = p_token and rp.status = 'recusado' and r.on_date >= app.org_today(r.organization_id)
    and exists (select 1 from app.roster_free(r.id) f where f.id = p_person);
  if not found then raise exception 'Esta pessoa não está mais disponível. Escolha outra.'; end if;
end $$;

-- O líder aprova: a pessoa indicada entra na mesma função e recebe o próprio link.
create function public.approve_substitute(p_id uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v public.roster_people; v_new uuid;
begin
  select * into v from public.roster_people where id = p_id for update;
  if v.id is null or not app.leads_sector(v.sector_id) then raise exception 'Você não cuida deste setor.' using errcode = '42501'; end if;
  if v.status <> 'recusado' or v.suggested_id is null then raise exception 'Esta troca não está mais aberta.'; end if;
  v_new := public.assign_roster(v.roster_id, v.role_id, v.suggested_id);
  update public.roster_people set suggested_id = null where id = p_id;
  return v_new;
end $$;

-- ---------------------------------------------------------------- CPF e RG só enquanto servem
-- Trinta dias depois do evento, o documento sai da inscrição. O resto fica, para o histórico.
create function public.expire_event_documents() returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare n integer;
begin
  update public.event_registrations r set document = null, document_type = null
  from public.events e where e.id = r.event_id and r.document is not null and coalesce(e.ends_at, e.starts_at) < now() - interval '30 days';
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- resumo do extrato
-- O mês do movimento mais recente da conta e o anterior. Movimento ignorado não entra.
create function public.statement_months(p_account uuid)
returns table (month date, income_cents bigint, expense_cents bigint, lines integer, pending integer)
language sql stable security invoker set search_path = '' as $$
  with last as (select date_trunc('month', max(s.posted_date))::date as m from public.statement_lines s where s.financial_account_id = p_account and s.status <> 'ignorado')
  select x.m, coalesce(sum(s.net_cents) filter (where s.net_cents > 0), 0)::bigint, coalesce(-sum(s.net_cents) filter (where s.net_cents < 0), 0)::bigint,
    count(s.id)::integer, (count(*) filter (where s.status = 'pendente'))::integer
  from last cross join lateral (values (last.m), ((last.m - interval '1 month')::date)) x (m)
  left join public.statement_lines s on s.financial_account_id = p_account and s.status <> 'ignorado' and s.posted_date >= x.m and s.posted_date < x.m + interval '1 month'
  where last.m is not null group by x.m order by x.m desc
$$;

-- ---------------------------------------------------------------- busca única
-- Com as permissões de quem procura: cada um acha só o que já pode abrir.
create function public.search_all(p_org uuid, p_q text)
returns table (kind text, ref text, title text, detail text)
language sql stable security invoker set search_path = '' as $$
  with q as (select string_to_array(app.plain(left(p_q, 60)), ' ') as words, regexp_replace(coalesce(p_q, ''), '\D', '', 'g') as digits
             where length(app.plain(p_q)) >= 2)
  (select 'pessoa', p.id::text, p.full_name, coalesce(p.phone, p.email) from public.people p, q
    where p.organization_id = p_org and (app.has_words(p.full_name, q.words) or (length(q.digits) >= 4 and p.phone like '%' || q.digits || '%') or (p_q like '%@%' and p.email like lower(trim(p_q)) || '%'))
    order by p.is_active desc, p.full_name limit 8)
  union all
  (select 'setor', s.slug, s.name, null from public.sectors s, q where s.organization_id = p_org and s.is_active and app.has_words(s.name, q.words) and app.leads_sector(s.id) order by s.sort limit 5)
  union all
  (select 'arca', a.slug, a.name, a.address from public.arks a, q where a.organization_id = p_org and a.is_active and app.has_words(a.name, q.words) and app.leads_ark(a.id) order by a.sort limit 5)
  union all
  (select 'evento', e.id::text, e.title, e.starts_at::text from public.events e, q where e.organization_id = p_org and app.has_words(e.title, q.words) order by e.starts_at desc limit 5)
  union all
  (select 'escala', r.id::text, r.title, r.on_date::text from public.rosters r, q where r.organization_id = p_org and app.has_words(r.title, q.words) order by r.on_date desc limit 5)
  union all
  (select 'curso', c.id::text, c.title, null from public.courses c, q where c.organization_id = p_org and app.has_words(c.title, q.words) order by c.title limit 5)
  union all
  (select 'lancamento', j.id::text, j.description, j.cash_date::text from public.journal_entries j, q
    where j.organization_id = p_org and (app.has_words(j.description, q.words) or j.number::text = trim(p_q)) order by j.cash_date desc, j.number desc limit 8)
$$;

-- ---------------------------------------------------------------- permissões
revoke execute on function app.plain(text), app.person_keys(text, text, text), app.care_month(uuid, date), app.roster_free(uuid), app.short_name(text), app.has_words(text, text[]),
  public.import_people(uuid, jsonb, boolean, boolean), public.pastor_report(uuid, date), public.report_error(text, text), public.resolve_errors(uuid),
  public.roster_swap(uuid), public.suggest_substitute(uuid, uuid), public.approve_substitute(uuid), public.expire_event_documents(),
  public.statement_months(uuid), public.search_all(uuid, text) from public, anon, authenticated;
grant execute on function app.plain(text), app.has_words(text, text[]),
  public.import_people(uuid, jsonb, boolean, boolean), public.pastor_report(uuid, date), public.resolve_errors(uuid), public.approve_substitute(uuid),
  public.statement_months(uuid), public.search_all(uuid, text) to authenticated;
grant execute on function public.roster_swap(uuid), public.suggest_substitute(uuid, uuid), public.report_error(text, text), public.expire_event_documents() to service_role;

-- ====================================================================
-- migrations/20261229000100_unidades_e_pastores.sql
-- ====================================================================
-- Proclamai360: unidades da igreja (sede e congregações) e hierarquia de pastores.
-- Presidente cuida de todas as unidades; local cuida da unidade dele; auxiliar vê o mesmo que o local, sem excluir.
-- Setores, arcas, pessoas, visitantes, eventos e Kids pertencem a uma unidade. O que já existe fica na sede.

-- ---------------------------------------------------------------- unidade de cada acesso
alter table public.access_grants add column unit_id uuid;
alter table public.access_grants add column pastor_rank text check (pastor_rank in ('presidente', 'local', 'auxiliar'));
alter table public.access_grants add foreign key (organization_id, unit_id) references public.units (organization_id, id);
update public.access_grants set pastor_rank = 'presidente' where level = 'pastor';

create function app.main_unit(p_org uuid) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare v uuid;
begin
  select id into v from public.units where organization_id = p_org and is_active order by (kind = 'sede') desc, created_at limit 1;
  if v is null then insert into public.units (organization_id, name) values (p_org, 'Sede') returning id into v; end if;
  return v;
end $$;

-- A unidade escolhida no alto da tela chega no cabeçalho do pedido. Só estreita o que a pessoa já pode ver, nunca alarga.
create function app.asked_unit() returns uuid
language sql stable set search_path = '' as $$
  select case when h.v ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then h.v::uuid end
  from (select nullif(current_setting('request.headers', true), '')::json ->> 'x-unit' as v) h
$$;
create function app.in_scope(p_unit uuid) returns boolean
language sql stable set search_path = '' as $$ select coalesce(app.asked_unit() = p_unit, app.asked_unit() is null) $$;

-- Cuida da igreja inteira: administrador ou pastor presidente.
create or replace function app.oversees(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.is_admin(p_org) or (app.mfa_satisfied(p_org) and exists (
    select 1 from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor' and g.unit_id is null))
$$;
-- É pastor de alguma unidade ou da igreja inteira. Serve para criar: o cadastro nasce na unidade da pessoa.
create function app.oversees_any(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.is_admin(p_org) or (app.mfa_satisfied(p_org) and exists (
    select 1 from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor'))
$$;
create function app.oversees_unit(p_unit uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.in_scope(p_unit) and exists (
    select 1 from public.units u where u.id = p_unit and (app.oversees(u.organization_id) or (app.mfa_satisfied(u.organization_id) and exists (
      select 1 from public.access_grants g
      where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor' and g.unit_id = u.id))))
$$;
-- Unidades em que a pessoa tem algum acesso.
create function app.my_units(p_org uuid) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select u.id from public.units u where u.organization_id = p_org and (app.is_admin(p_org) or exists (
    select 1 from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null and (g.unit_id is null or g.unit_id = u.id)))
$$;
create function app.sees_unit(p_org uuid, p_unit uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.in_scope(p_unit) and p_unit in (select app.my_units(p_org))
$$;
-- Onde nasce um cadastro novo: a unidade escolhida, se a pessoa pode usá-la; senão a dela; senão a sede.
create function app.new_unit(p_org uuid) returns uuid
language plpgsql volatile security definer set search_path = '' as $$
declare v uuid;
begin
  select u.id into v from public.units u where u.id = app.asked_unit() and u.organization_id = p_org and u.is_active
    and (auth.uid() is null or u.id in (select app.my_units(p_org)));
  if v is null and auth.uid() is not null and not app.oversees(p_org) then
    select g.unit_id into v from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null and g.unit_id is not null
    order by (g.level = 'pastor') desc, g.created_at limit 1;
  end if;
  return coalesce(v, app.main_unit(p_org));
end $$;

-- ---------------------------------------------------------------- unidade em cada cadastro
alter table public.sectors add column unit_id uuid;
alter table public.sectors add column base text; -- o que o setor é (kids, consolidacao, libertai), igual em todas as unidades
alter table public.arks add column unit_id uuid;
alter table public.people add column unit_id uuid;
alter table public.events add column unit_id uuid;
alter table public.kids add column unit_id uuid;
alter table public.kid_checkins add column unit_id uuid;
alter table public.visitor_journeys add column unit_id uuid;
alter table public.units add column kids_screen uuid not null default gen_random_uuid();

update public.sectors set unit_id = app.main_unit(organization_id), base = slug;
update public.arks set unit_id = app.main_unit(organization_id);
update public.people set unit_id = app.main_unit(organization_id);
update public.events set unit_id = app.main_unit(organization_id);
update public.kids set unit_id = app.main_unit(organization_id);
update public.kid_checkins set unit_id = app.main_unit(organization_id);
update public.visitor_journeys set unit_id = app.main_unit(organization_id);
update public.access_grants set unit_id = app.main_unit(organization_id) where level in ('lider_setor', 'lider_arca');
update public.units u set kids_screen = s.token from public.kid_screens s where u.id = app.main_unit(s.organization_id);

create function app.fill_unit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if tg_table_name = 'sectors' then
    new.base := coalesce(new.base, case when new.slug ~ '-[0-9]+$' then nullif(app.new_slug(new.name), '') end, new.slug);
  elsif tg_table_name = 'events' then
    -- o evento é da unidade do setor que recebe
    if new.sector_id is not null and (tg_op = 'INSERT' or new.sector_id is distinct from old.sector_id) then
      select unit_id into v from public.sectors where id = new.sector_id;
      if auth.uid() is not null and v not in (select app.my_units(new.organization_id)) then raise exception 'Escolha um setor da sua unidade.' using errcode = '42501'; end if;
      new.unit_id := v;
    end if;
  elsif tg_table_name = 'kid_checkins' then
    select unit_id into new.unit_id from public.kids where id = new.kid_id;
  elsif tg_table_name = 'visitor_journeys' then
    select unit_id into new.unit_id from public.people where id = new.person_id;
  end if;
  -- quem ganha acesso e ainda não tinha cadastro nasce na unidade do acesso
  if tg_table_name = 'people' and new.unit_id is null then new.unit_id := nullif(current_setting('app.person_unit', true), '')::uuid; end if;
  new.unit_id := coalesce(new.unit_id, app.new_unit(new.organization_id));
  return new;
end $$;
create trigger fill_unit before insert on public.sectors for each row execute function app.fill_unit();
create trigger fill_unit before insert on public.arks for each row execute function app.fill_unit();
create trigger fill_unit before insert on public.people for each row execute function app.fill_unit();
create trigger fill_unit before insert or update of sector_id on public.events for each row execute function app.fill_unit();
create trigger fill_unit before insert on public.kids for each row execute function app.fill_unit();
create trigger fill_unit before insert on public.kid_checkins for each row execute function app.fill_unit();
create trigger fill_unit before insert on public.visitor_journeys for each row execute function app.fill_unit();

do $$
declare t text;
begin
  foreach t in array array['sectors', 'arks', 'people', 'events', 'kids', 'kid_checkins', 'visitor_journeys'] loop
    execute format('alter table public.%I alter column unit_id set not null', t);
    execute format('alter table public.%I add foreign key (organization_id, unit_id) references public.units (organization_id, id)', t);
    execute format('create index on public.%I (unit_id)', t);
  end loop;
end $$;

-- O nível chega como pastor_presidente, pastor_local ou pastor_auxiliar e é guardado como pastor mais a posição.
create function app.fill_grant() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_unit uuid := nullif(current_setting('app.grant_unit', true), '')::uuid;
begin
  if new.level like 'pastor\_%' then new.pastor_rank := substr(new.level, 8); new.level := 'pastor'; end if;
  if new.level = 'pastor' then
    new.pastor_rank := coalesce(new.pastor_rank, 'presidente');
    new.unit_id := case when new.pastor_rank <> 'presidente' then v_unit end;
    if new.pastor_rank <> 'presidente' and new.unit_id is null then raise exception 'Escolha a unidade do pastor.'; end if;
  elsif new.level = 'supervisor_arcas' then new.unit_id := v_unit;
  elsif new.level = 'lider_setor' then select unit_id into new.unit_id from public.sectors where id = new.sector_id;
  elsif new.level = 'lider_arca' then select unit_id into new.unit_id from public.arks where id = new.ark_id;
  end if;
  return new;
end $$;
create trigger fill_grant before insert on public.access_grants for each row execute function app.fill_grant();
alter table public.access_grants add constraint access_grants_pastor
  check (case when level = 'pastor' then pastor_rank is not null and (pastor_rank = 'presidente') = (unit_id is null) else pastor_rank is null end);

create function public.grant_level(p_org uuid, p_user uuid, p_name text, p_phone text, p_level text, p_unit uuid, p_sector uuid, p_ark uuid, p_helper boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if p_unit is not null and not exists (select 1 from public.units where id = p_unit and organization_id = p_org and is_active) then raise exception 'Unidade não encontrada.'; end if;
  perform set_config('app.grant_unit', coalesce(p_unit::text, ''), true);
  perform set_config('app.person_unit', coalesce(p_unit, (select unit_id from public.sectors where id = p_sector), (select unit_id from public.arks where id = p_ark))::text, true);
  v_id := public.grant_access(p_org, p_user, p_name, p_phone, p_level, p_sector, p_ark, p_helper);
  perform set_config('app.grant_unit', '', true), set_config('app.person_unit', '', true);
  return v_id;
end $$;
create function public.change_level(p_org uuid, p_user uuid, p_grant uuid, p_level text, p_unit uuid, p_sector uuid, p_ark uuid, p_helper boolean, p_keep boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if p_unit is not null and not exists (select 1 from public.units where id = p_unit and organization_id = p_org and is_active) then raise exception 'Unidade não encontrada.'; end if;
  perform set_config('app.grant_unit', coalesce(p_unit::text, ''), true);
  perform set_config('app.person_unit', coalesce(p_unit, (select unit_id from public.sectors where id = p_sector), (select unit_id from public.arks where id = p_ark))::text, true);
  perform public.change_access(p_org, p_user, p_grant, p_level, p_sector, p_ark, p_helper, p_keep);
  perform set_config('app.grant_unit', '', true), set_config('app.person_unit', '', true);
end $$;

-- ---------------------------------------------------------------- quem cuida do quê, agora por unidade
create or replace function app.leads_ark(p_ark uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.arks a where a.id = p_ark and app.in_scope(a.unit_id) and app.mfa_satisfied(a.organization_id) and (
      app.oversees_unit(a.unit_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.organization_id = a.organization_id
          and ((g.level = 'supervisor_arcas' and (g.unit_id is null or g.unit_id = a.unit_id)) or (g.level = 'lider_arca' and g.ark_id = a.id)))))
$$;
create or replace function app.leads_sector(p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.sectors s where s.id = p_sector and app.in_scope(s.unit_id) and app.mfa_satisfied(s.organization_id) and (
      app.oversees_unit(s.unit_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and g.sector_id = s.id)))
$$;
create function app.visitors_of(p_unit uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.oversees_unit(p_unit) or exists (select 1 from public.sectors s where s.unit_id = p_unit and s.base = 'consolidacao' and app.leads_sector(s.id))
$$;
create function app.kids_of(p_unit uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.oversees_unit(p_unit) or exists (select 1 from public.sectors s where s.unit_id = p_unit and s.base = 'kids' and app.leads_sector(s.id))
$$;
create function app.event_of(p_unit uuid, p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app.oversees_unit(p_unit) or (p_sector is not null and app.leads_sector(p_sector)), false)
$$;
create function app.journey_of(p_unit uuid, p_org uuid, p_owner uuid, p_ark uuid, p_open boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app.visitors_of(p_unit)
    or (p_open and p_owner = auth.uid() and app.in_scope(p_unit) and app.in_church(p_org) and app.mfa_satisfied(p_org))
    or (p_open and p_ark is not null and app.leads_ark(p_ark)), false)
$$;
-- O pastor auxiliar acompanha tudo da unidade, mas não exclui. Se também lidera um setor ou arca, exclui como líder.
create function app.may_delete(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.is_admin(p_org) or exists (
    select 1 from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null and g.pastor_rank is distinct from 'auxiliar')
$$;
create function app.visitor_team(p_unit uuid) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.user_id from public.memberships m join public.units u on u.organization_id = m.organization_id where u.id = p_unit and m.is_active and m.role = 'admin'
  union
  select g.user_id from public.access_grants g left join public.sectors s on s.id = g.sector_id
    where g.revoked_at is null and g.unit_id = p_unit and (g.pastor_rank = 'local' or (g.level = 'lider_setor' and s.base = 'consolidacao'))
$$;

create or replace function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
  union
  select p.id from public.people p where p.unit_id in (
    select u.id from public.units u join public.access_grants g on g.organization_id = u.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor' and app.oversees_unit(u.id))
  union
  select sp.person_id from public.sector_people sp
    join public.access_grants g on g.sector_id = sp.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor'
      and app.mfa_satisfied(g.organization_id)
  union
  select r.person_id from public.sector_referrals r
    join public.access_grants g on g.sector_id = r.sector_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and r.closed_at is null
      and app.mfa_satisfied(g.organization_id)
  union
  select ap.person_id from public.ark_people ap join public.arks a on a.id = ap.ark_id
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and ((g.level = 'supervisor_arcas' and (g.unit_id is null or g.unit_id = a.unit_id)) or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
      and app.mfa_satisfied(g.organization_id)
  union
  select j.person_id from public.visitor_journeys j
    where app.journey_of(j.unit_id, j.organization_id, j.owner_id, j.ark_id, j.closed_at is null)
$$;

alter policy people_select on public.people using ((app.is_admin(organization_id) and app.in_scope(unit_id)) or id in (select app.visible_people()));
alter policy arks_select on public.arks using (app.sees_unit(organization_id, unit_id));
alter policy sectors_select on public.sectors using (app.sees_unit(organization_id, unit_id));
alter policy events_select on public.events using (app.event_of(unit_id, sector_id));
alter policy kids_select on public.kids using (app.kids_of(unit_id));
alter policy kid_checkins_select on public.kid_checkins using (app.kids_of(unit_id));
alter policy visitor_journeys_select on public.visitor_journeys using (app.journey_of(unit_id, organization_id, owner_id, ark_id, closed_at is null));
alter policy units_select on public.units using (app.in_church(organization_id));
create policy rosters_auxiliar on public.rosters as restrictive for delete to authenticated using (app.may_delete(organization_id));
create policy ark_meetings_auxiliar on public.ark_meetings as restrictive for delete to authenticated using (app.may_delete(organization_id));
create policy prayer_requests_auxiliar on public.prayer_requests as restrictive for delete to authenticated using (app.may_delete(organization_id));

-- ---------------------------------------------------------------- funções que passam a conferir a unidade
-- Cada linha troca um trecho exato de uma função que já existe. Se o trecho não estiver lá, a migração inteira para.
create function pg_temp.swap(p_fn text, variadic p_pairs text[]) returns void
language plpgsql as $f$
declare v_oid oid; v_def text; i integer;
begin
  select p.oid into strict v_oid from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace where n.nspname || '.' || p.proname = p_fn;
  -- Texto colado do Windows no SQL Editor chega com CR no fim da linha, tanto aqui quanto nas funções já gravadas.
  v_def := replace(pg_catalog.pg_get_functiondef(v_oid), chr(13), '');
  for i in 1 .. array_length(p_pairs, 1) loop p_pairs[i] := replace(p_pairs[i], chr(13), ''); end loop;
  for i in 1 .. array_length(p_pairs, 1) by 2 loop
    if position(p_pairs[i] in v_def) = 0 then raise exception 'Trecho não encontrado em %: %', p_fn, p_pairs[i]; end if;
    v_def := replace(v_def, p_pairs[i], p_pairs[i + 1]);
  end loop;
  execute v_def;
end $f$;

do $do$
begin
  perform pg_temp.swap('app.seed_organization', 'values (p_org, ''Sede'', ''sede'')', 'values (p_org, ''Sede'', ''sede'') on conflict do nothing');
  perform pg_temp.swap('app.manages_visitors', 's.slug = ''consolidacao''', 's.base = ''consolidacao''');
  perform pg_temp.swap('app.serves_kids', 's.slug = ''kids''', 's.base = ''kids''');
  -- pessoas
  perform pg_temp.swap('public.save_person', 'if not (app.oversees(p_org)', '-- quem entra direto em um setor ou arca nasce na unidade dele
  perform set_config(''app.person_unit'', coalesce((select unit_id from public.sectors where id = p_sector), (select unit_id from public.arks where id = p_ark))::text, true);
  if not (app.oversees_any(p_org)');
  perform pg_temp.swap('public.import_people', 'app.oversees(p_org)', 'app.oversees_any(p_org)');
  perform pg_temp.swap('public.find_people', 'where p.organization_id = p_org and p.is_active', 'where p.organization_id = p_org and app.sees_unit(p_org, p.unit_id) and p.is_active');
  perform pg_temp.swap('public.add_to_group',
    'if v_org is null then', 'if v_org is null or not exists (select 1 from public.people p where p.id = p_person and p.unit_id in (select app.my_units(v_org))) then');
  perform pg_temp.swap('public.church_leaders', 'g.revoked_at is null and', 'g.revoked_at is null and (g.unit_id is null or app.sees_unit(p_org, g.unit_id)) and');
  perform pg_temp.swap('public.refer_person', 's.slug = ''libertai''', 's.base = ''libertai''');
  -- visitantes
  perform pg_temp.swap('public.assign_journey', 'declare v_org uuid;', 'declare v_org uuid; v_unit uuid;',
    'select organization_id into v_org', 'select organization_id, unit_id into v_org, v_unit', 'app.manages_visitors(v_org)', 'app.visitors_of(v_unit)');
  perform pg_temp.swap('public.journey_owners', 'where g.organization_id = p_org and g.revoked_at is null', 'where g.organization_id = p_org and g.revoked_at is null and (g.unit_id is null or app.sees_unit(p_org, g.unit_id))');
  perform pg_temp.swap('public.move_journey', 'app.follows_journey(v.organization_id,', 'app.journey_of(v.unit_id, v.organization_id,');
  perform pg_temp.swap('public.visitor_summary', 'app.manages_visitors(p_org)', 'app.visitors_of(unit_id)');
  perform pg_temp.swap('public.visitor_manager_devices',
    'join app.visitor_managers() m on m.user_id = d.user_id', 'join public.units u on u.id = coalesce(app.asked_unit(), app.main_unit(u.organization_id)) join lateral app.visitor_team(u.id) m (user_id) on m.user_id = d.user_id',
    'm.organization_id', 'u.organization_id', 'STABLE', 'VOLATILE');
  perform pg_temp.swap('public.claim_visitor_reminders', 'select j.organization_id, j.owner_id,', 'select j.organization_id, j.unit_id, j.owner_id,',
    'join app.visitor_managers() m on m.organization_id = l.organization_id', 'cross join lateral app.visitor_team(l.unit_id) m (user_id)');
  -- eventos
  perform pg_temp.swap('public.check_in_event', 'app.serves_event(e.organization_id, e.sector_id)', 'app.event_of(e.unit_id, e.sector_id)',
    'insert into public.people (organization_id, full_name', 'insert into public.people (unit_id, organization_id, full_name', 'values (r.organization_id, r.full_name', 'values (e.unit_id, r.organization_id, r.full_name');
  perform pg_temp.swap('public.event_people', 'app.serves_event(e.organization_id, e.sector_id)', 'app.event_of(e.unit_id, e.sector_id)', 'app.oversees(e.organization_id)', 'app.oversees_unit(e.unit_id)');
  perform pg_temp.swap('public.event_totals', 'app.serves_event(e.organization_id, e.sector_id)', 'app.event_of(e.unit_id, e.sector_id)');
  perform pg_temp.swap('public.delete_event', 'not app.oversees(v_org)', 'not app.may_delete(v_org) or not app.oversees_unit((select unit_id from public.events where id = p_id))');
  perform pg_temp.swap('public.remove_registration', 'app.oversees(e.organization_id)', 'app.oversees_unit(e.unit_id) and app.may_delete(e.organization_id)');
  perform pg_temp.swap('public.set_event_status', 'not app.oversees(v_org)', 'not app.oversees_unit((select unit_id from public.events where id = p_id))');
  perform pg_temp.swap('public.save_event', 'not app.oversees(v_org)', 'not (case when p_id is null then app.oversees_any(v_org) else app.oversees_unit((select unit_id from public.events where id = p_id)) end)');
  perform pg_temp.swap('app.public_event', '''slug'', e.slug,', '''slug'', e.slug, ''unit'', (select u.name from public.units u where u.id = e.unit_id and (select count(*) from public.units x where x.organization_id = e.organization_id and x.is_active) > 1),');
  -- Kids
  perform pg_temp.swap('public.delete_kid', 'not app.serves_kids(v_org)', 'not app.may_delete(v_org) or not app.kids_of((select unit_id from public.kids where id = p_id))');
  perform pg_temp.swap('public.kid_call', 'app.serves_kids(c.organization_id)', 'app.kids_of(c.unit_id)');
  perform pg_temp.swap('public.kid_check_in', 'app.serves_kids(k.organization_id)', 'app.kids_of(k.unit_id)');
  perform pg_temp.swap('public.kid_check_out', 'app.serves_kids(c.organization_id)', 'app.kids_of(c.unit_id)');
  perform pg_temp.swap('public.kid_links', 'app.serves_kids(p_org)', 'app.kids_of(k.unit_id)');
  perform pg_temp.swap('public.save_kid', 'app.serves_kids(v_org)', 'app.kids_of(coalesce((select unit_id from public.kids where id = p_id), app.new_unit(v_org)))');
  perform pg_temp.swap('public.kid_screen', 'c.organization_id = s.organization_id', 'c.unit_id = s.id', 'from public.kid_screens s where s.token = p_token', 'from public.units s where s.kids_screen = p_token');
  perform pg_temp.swap('public.kid_screen_link', 'app.serves_kids(p_org)', 'app.kids_of(app.new_unit(p_org))',
    'insert into public.kid_screens (organization_id) values (p_org) on conflict do nothing;', '', 'select token into v from public.kid_screens where organization_id = p_org;', 'select kids_screen into v from public.units where id = app.new_unit(p_org);');
  perform pg_temp.swap('public.delete_item', 'not app.manages_visitors(v_org)', 'not app.may_delete(v_org) or not app.visitors_of((select unit_id from public.visitor_journeys where id = p_id))',
    'not app.serves_kids(v_org)', 'not app.may_delete(v_org) or not app.kids_of((select unit_id from public.kid_checkins where id = p_id))');
  -- arcas e setores: o nome só não se repete dentro da mesma unidade
  perform pg_temp.swap('public.save_group',
    'from public.sectors where organization_id = p_org and lower(name)', 'from public.sectors where unit_id = coalesce((select unit_id from public.sectors where id = p_id), app.new_unit(p_org)) and lower(name)',
    'from public.arks where organization_id = p_org and lower(name)', 'from public.arks where unit_id = coalesce((select unit_id from public.arks where id = p_id), app.new_unit(p_org)) and lower(name)');
  -- relatório do mês: a unidade escolhida ou, sem escolha, todas as que a pessoa cuida
  perform pg_temp.swap('app.care_month',
    'where v.organization_id = p_org and (v.created_at', 'where v.organization_id = p_org and app.oversees_unit(v.unit_id) and (v.created_at',
    'where v.organization_id = p_org and v.step', 'where v.organization_id = p_org and app.oversees_unit(v.unit_id) and v.step',
    'where x.organization_id = p_org and x.on_date', 'where x.organization_id = p_org and app.oversees_unit((select unit_id from public.arks where id = x.ark_id)) and x.on_date',
    'where s.organization_id = p_org and s.on_date', 'where s.organization_id = p_org and app.oversees_unit((select unit_id from public.sectors where id = s.sector_id)) and s.on_date',
    'where x.organization_id = p_org and x.status', 'where x.organization_id = p_org and app.oversees_unit(x.unit_id) and x.status',
    'where c.organization_id = p_org and', 'where c.organization_id = p_org and app.oversees_unit(c.unit_id) and',
    'from public.prayer_requests q where q.organization_id = p_org and', 'from public.prayer_requests q where q.organization_id = p_org and app.oversees_unit((select unit_id from public.arks where id = q.ark_id)) and',
    'from public.sector_referrals q where q.organization_id = p_org and', 'from public.sector_referrals q where q.organization_id = p_org and app.oversees_unit((select unit_id from public.sectors where id = q.sector_id)) and');
  perform pg_temp.swap('public.pastor_report', 'not app.oversees(p_org)', 'not app.oversees_any(p_org)',
    'where k.organization_id = p_org and k.is_active)', 'where k.organization_id = p_org and app.oversees_unit(k.unit_id) and k.is_active)',
    'where m.organization_id = p_org group by', 'where m.organization_id = p_org and app.oversees_unit(k.unit_id) group by',
    'where r.organization_id = p_org and r.closed_at', 'where r.organization_id = p_org and app.oversees_unit(s.unit_id) and r.closed_at');
  -- avisos do dia: cada pastor local recebe só os da unidade dele
  perform pg_temp.swap('public.claim_daily_notices',
    'select m.organization_id, m.user_id from public.memberships m where', 'select m.organization_id, m.user_id, null::uuid as unit_id from public.memberships m where',
    'select g.organization_id, g.user_id from public.access_grants g where', 'select g.organization_id, g.user_id, g.unit_id from public.access_grants g where',
    'where v.organization_id = o.id and e.sector_id is null', 'where v.organization_id = o.id and e.sector_id is null and (v.unit_id is null or v.unit_id = e.unit_id)',
    'from orgs o cross join lateral (
      select count(*)::integer as active,', 'from orgs o join lateral (
      select v.user_id, v.unit_id from overseers v where v.organization_id = o.id
      union
      select g.user_id, g.unit_id from public.access_grants g where g.organization_id = o.id and g.level = ''supervisor_arcas'' and g.revoked_at is null
    ) s on true cross join lateral (
      select s.user_id, count(*)::integer as active,',
    'from public.arks a where a.organization_id = o.id and a.is_active', 'from public.arks a where a.organization_id = o.id and (s.unit_id is null or s.unit_id = a.unit_id) and a.is_active',
    '    join lateral (
      select v.user_id from overseers v where v.organization_id = o.id
      union
      select g.user_id from public.access_grants g where g.organization_id = o.id and g.level = ''supervisor_arcas'' and g.revoked_at is null
    ) u on true
', '', 'select o.id, o.today, u.user_id, ''arcas_semana''', 'select distinct on (o.id, s.user_id) o.id, o.today, s.user_id, ''arcas_semana''');
end $do$;

-- ---------------------------------------------------------------- cadastro das unidades (administrador)
create function public.save_unit(p_org uuid, p_id uuid, p_name text, p_copy boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_id uuid := p_id; s public.sectors; v_main uuid; v_new uuid; v_slug text; n integer;
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if length(v_name) not between 2 and 120 then raise exception 'Informe o nome da unidade.'; end if;
  if exists (select 1 from public.units where organization_id = p_org and lower(name) = lower(v_name) and id is distinct from p_id) then raise exception 'Já existe uma unidade com este nome.'; end if;
  if v_id is not null then
    update public.units set name = v_name where id = v_id and organization_id = p_org;
    if not found then raise exception 'Unidade não encontrada.'; end if;
    return v_id;
  end if;
  v_main := app.main_unit(p_org);
  insert into public.units (organization_id, parent_id, name, kind) values (p_org, v_main, v_name, 'congregacao') returning id into v_id;
  if coalesce(p_copy, false) then
    -- os mesmos setores e funções de escala da sede, sem pessoas nem líderes
    for s in select * from public.sectors where unit_id = v_main and is_active order by sort loop
      n := 2;
      loop
        v_slug := left(s.base, 36) || '-' || n;
        exit when not exists (select 1 from public.sectors where organization_id = p_org and slug = v_slug);
        n := n + 1;
      end loop;
      insert into public.sectors (organization_id, unit_id, slug, base, name, description, sort)
      values (p_org, v_id, v_slug, s.base, s.name, s.description, s.sort) returning id into v_new;
      insert into public.duty_roles (organization_id, sector_id, name, sort)
      select p_org, v_new, d.name, d.sort from public.duty_roles d where d.sector_id = s.id and d.is_active;
    end loop;
  end if;
  return v_id;
end $$;

create function public.set_unit_active(p_org uuid, p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if not coalesce(p_active, false) then
    if p_id = app.main_unit(p_org) then raise exception 'A sede não pode ser desativada.'; end if;
    if exists (select 1 from public.access_grants where unit_id = p_id and revoked_at is null) then
      raise exception 'Ainda há pastor ou líder nesta unidade. Mude o acesso deles em Usuários e depois desative.';
    end if;
  end if;
  update public.units set is_active = coalesce(p_active, false) where id = p_id and organization_id = p_org;
  if not found then raise exception 'Unidade não encontrada.'; end if;
end $$;

-- Leva uma pessoa, uma arca ou um setor para outra unidade. Quem lidera vai junto com a arca ou o setor.
create function public.move_unit(p_org uuid, p_type text, p_id uuid, p_unit uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if not exists (select 1 from public.units where id = p_unit and organization_id = p_org and is_active) then raise exception 'Unidade não encontrada.'; end if;
  if p_type = 'pessoa' then
    update public.people set unit_id = p_unit where id = p_id and organization_id = p_org;
    if not found then raise exception 'Cadastro não encontrado.'; end if;
    update public.visitor_journeys set unit_id = p_unit where person_id = p_id;
  elsif p_type = 'arca' then
    if exists (select 1 from public.arks a join public.arks b on b.id = p_id and lower(a.name) = lower(b.name) and a.id <> b.id where a.unit_id = p_unit) then raise exception 'Já existe uma arca com este nome na unidade.'; end if;
    update public.arks set unit_id = p_unit where id = p_id and organization_id = p_org;
    if not found then raise exception 'Cadastro não encontrado.'; end if;
    update public.access_grants set unit_id = p_unit where ark_id = p_id and level = 'lider_arca';
  elsif p_type = 'setor' then
    if exists (select 1 from public.sectors a join public.sectors b on b.id = p_id and lower(a.name) = lower(b.name) and a.id <> b.id where a.unit_id = p_unit) then raise exception 'Já existe um setor com este nome na unidade.'; end if;
    update public.sectors set unit_id = p_unit where id = p_id and organization_id = p_org;
    if not found then raise exception 'Cadastro não encontrado.'; end if;
    update public.access_grants set unit_id = p_unit where sector_id = p_id and level = 'lider_setor';
    update public.events set unit_id = p_unit where sector_id = p_id;
  else raise exception 'Cadastro inválido.'; end if;
end $$;

-- Para o formulário do visitante: só os nomes das unidades abertas.
create function public.public_units() returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select u.id, u.name from public.units u
  where u.is_active and u.organization_id = (select o.id from public.organizations o order by o.created_at limit 1)
  order by (u.kind = 'sede') desc, u.created_at
$$;

-- ---------------------------------------------------------------- permissões
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid = p.pronamespace
    where n.nspname || '.' || p.proname in ('app.main_unit', 'app.asked_unit', 'app.in_scope', 'app.oversees_any', 'app.oversees_unit', 'app.my_units', 'app.sees_unit', 'app.new_unit', 'app.fill_unit', 'app.fill_grant',
      'app.visitors_of', 'app.kids_of', 'app.event_of', 'app.journey_of', 'app.may_delete', 'app.visitor_team',
      'public.grant_level', 'public.change_level', 'public.save_unit', 'public.set_unit_active', 'public.move_unit', 'public.public_units') loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function app.asked_unit(), app.in_scope(uuid), app.oversees_unit(uuid), app.sees_unit(uuid, uuid), app.visitors_of(uuid), app.kids_of(uuid), app.event_of(uuid, uuid),
  app.journey_of(uuid, uuid, uuid, uuid, boolean), app.may_delete(uuid),
  public.grant_level(uuid, uuid, text, text, text, uuid, uuid, uuid, boolean), public.change_level(uuid, uuid, uuid, text, uuid, uuid, uuid, boolean, boolean),
  public.save_unit(uuid, uuid, text, boolean), public.set_unit_active(uuid, uuid, boolean), public.move_unit(uuid, text, uuid, uuid) to authenticated;
grant execute on function public.public_units() to service_role;
grant select (unit_id) on public.kid_checkins to authenticated;

-- ====================================================================
-- migrations/20261230000100_formacao_e_portal.sql
-- ====================================================================
-- Ensinai: formação com disciplinas (a Rota, por exemplo), PDF e áudio nas aulas, perguntas do aluno com
-- resposta individual, média e situação, e o aluno ligado ao cadastro de pessoas da igreja.
-- Disciplina é um curso que pertence a uma formação. Quem está na formação está em todas as disciplinas dela.

create table public.programs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,70}$'),
  title text not null check (length(title) between 2 and 100),
  description text check (length(description) <= 3000),
  published boolean not null default false,
  enrollment boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (organization_id, id),
  unique (organization_id, slug)
);

alter table public.courses
  add column program_id uuid,
  add column program_position integer not null default 0,
  add column passing_grade numeric(4, 2) check (passing_grade between 0 and 10),   -- média mínima, de 0 a 10; vazia: sem aprovação por nota
  add column finished boolean not null default false,                              -- encerrado: a situação do aluno passa a ser a final
  add foreign key (organization_id, program_id) references public.programs (organization_id, id) on delete set null (program_id);
create index courses_program_idx on public.courses (program_id, program_position) where program_id is not null;

create table public.program_students (
  program_id uuid not null,
  student_id uuid not null,
  organization_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (program_id, student_id),
  foreign key (organization_id, program_id) references public.programs (organization_id, id) on delete cascade,
  foreign key (organization_id, student_id) references public.students (organization_id, id) on delete cascade
);
create index program_students_student_idx on public.program_students (student_id);

create table public.lesson_files (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  lesson_id uuid not null references public.lessons (id) on delete cascade,
  kind text not null check (kind in ('pdf', 'audio')),
  name text not null check (length(name) between 1 and 160),
  path text not null unique check (path like organization_id::text || '/' || lesson_id::text || '/%'),
  created_at timestamptz not null default now()
);
create index lesson_files_lesson_idx on public.lesson_files (lesson_id, created_at);

-- A conversa de um aluno sobre uma aula. Só ele e a equipe do Ensinai leem.
create table public.lesson_messages (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  lesson_id uuid not null references public.lessons (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  from_team boolean not null,
  body text not null check (length(body) between 1 and 3000),
  done boolean not null default false,          -- do aluno: a equipe já respondeu ou dispensou; da equipe: o aluno já leu
  created_at timestamptz not null default clock_timestamp(),
  created_by uuid references auth.users (id) on delete set null
);
create index lesson_messages_thread_idx on public.lesson_messages (lesson_id, student_id, created_at);
create index lesson_messages_student_idx on public.lesson_messages (student_id, created_at);

alter table public.grades add column comment text check (length(comment) between 1 and 500);
alter table public.students add column person_id uuid references public.people (id) on delete set null;
create index students_person_idx on public.students (person_id) where person_id is not null;

alter table public.programs enable row level security;
alter table public.program_students enable row level security;
alter table public.lesson_files enable row level security;
alter table public.lesson_messages enable row level security;
revoke all on public.programs, public.program_students, public.lesson_files, public.lesson_messages from anon, authenticated;
grant select on public.programs, public.program_students, public.lesson_files, public.lesson_messages to authenticated;
create policy programs_select on public.programs for select to authenticated using (app.teaches(organization_id));
create policy program_students_select on public.program_students for select to authenticated using (app.teaches(organization_id));
create policy lesson_files_select on public.lesson_files for select to authenticated using (app.teaches(organization_id));
create policy lesson_messages_select on public.lesson_messages for select to authenticated using (app.teaches(organization_id));
create trigger audit_programs after insert or update or delete on public.programs for each row execute function app.audit();
create trigger audit_lesson_files after insert or delete on public.lesson_files for each row execute function app.audit();

-- ---------------------------------------------------------------- arquivos das aulas
-- Caminho: {igreja}/{aula}/{arquivo}. O aluno baixa por um endereço que vence, criado pelo servidor.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('aulas', 'aulas', false, 52428800, array['application/pdf', 'audio/mpeg', 'audio/mp4', 'audio/x-m4a', 'audio/aac', 'audio/ogg'])
on conflict (id) do update set public = false;
create policy aulas_select on storage.objects for select to authenticated
  using (bucket_id = 'aulas' and app.teaches(app.try_uuid((storage.foldername(name))[1])));
create policy aulas_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'aulas' and app.teaches(app.try_uuid((storage.foldername(name))[1])));

create function public.add_lesson_file(p_lesson uuid, p_path text, p_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare l public.lessons; v_id uuid; v_kind text := case lower(substring(p_path from '\.([a-zA-Z0-9]+)$')) when 'pdf' then 'pdf' when 'mp3' then 'audio' when 'm4a' then 'audio' when 'aac' then 'audio' when 'ogg' then 'audio' end;
begin
  select * into l from public.lessons where id = p_lesson for update;
  perform app.require_teacher(l.organization_id);
  if v_kind is null then raise exception 'Envie um PDF ou um áudio em MP3, M4A, AAC ou OGG.'; end if;
  if p_path not like l.organization_id::text || '/' || l.id::text || '/%' or not exists (select 1 from storage.objects where bucket_id = 'aulas' and name = p_path) then
    raise exception 'O arquivo não chegou. Envie de novo.';
  end if;
  if (select count(*) from public.lesson_files where lesson_id = l.id) >= 12 then raise exception 'Cada aula aceita até 12 arquivos.'; end if;
  insert into public.lesson_files (organization_id, lesson_id, kind, name, path)
  values (l.organization_id, l.id, v_kind, coalesce(nullif(left(trim(p_name), 160), ''), 'Arquivo'), p_path) returning id into v_id;
  return v_id;
end $$;

-- Devolve o caminho, para o servidor apagar o arquivo guardado.
create function public.delete_lesson_file(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_path text;
begin
  perform app.require_teacher((select organization_id from public.lesson_files where id = p_id));
  delete from public.lesson_files where id = p_id returning path into v_path;
  return v_path;
end $$;

-- ---------------------------------------------------------------- aluno e cadastro de pessoas
-- A pessoa da igreja com o mesmo WhatsApp (8 últimos números) e o mesmo primeiro nome. Com dúvida, não liga.
create function app.person_of_student(p_org uuid, p_name text, p_phone text) returns uuid
language sql stable security definer set search_path = '' as $$
  select case when count(*) = 1 then (array_agg(p.id))[1] end from public.people p
  where p.organization_id = p_org and right(p.phone, 8) = right(p_phone, 8)
    and split_part(app.plain(p.full_name), ' ', 1) = split_part(app.plain(p_name), ' ', 1)
$$;
create function app.link_new_student() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.person_id is null then new.person_id := app.person_of_student(new.organization_id, new.full_name, new.phone); end if;
  return new;
end $$;
create trigger students_link before insert on public.students for each row execute function app.link_new_student();
-- Quem já estudava e só agora entrou no cadastro da igreja.
create function app.link_new_person() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.students s set person_id = new.id
  where s.organization_id = new.organization_id and s.person_id is null and right(s.phone, 8) = right(new.phone, 8)
    and app.person_of_student(s.organization_id, s.full_name, s.phone) = new.id;
  return null;
end $$;
create trigger people_link_student after insert or update of full_name, phone on public.people
  for each row when (new.phone is not null) execute function app.link_new_person();
update public.students s set person_id = app.person_of_student(s.organization_id, s.full_name, s.phone) where s.person_id is null;

create function public.link_student(p_student uuid, p_person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.students where id = p_student;
  perform app.require_teacher(v_org);
  if p_person is not null and not exists (select 1 from public.people where id = p_person and organization_id = v_org) then raise exception 'Pessoa não encontrada.'; end if;
  update public.students set person_id = p_person where id = p_student;
end $$;

-- ---------------------------------------------------------------- média e situação
-- A média vai de 0 a 10, com todas as avaliações valendo o mesmo. A situação só fecha quando o professor encerra o curso.
create function app.course_result(c public.courses, p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('average', r.average, 'status', case
    when not c.finished then 'cursando'
    when c.passing_grade is null or r.total = 0 then 'concluido'
    when r.missing > 0 then 'falta_nota'
    when r.average >= c.passing_grade then 'aprovado'
    else 'recuperacao' end)
  from (select round(avg(g.grade / a.max_grade * 10), 1) as average, count(*) as total, count(*) filter (where g.grade is null) as missing
    from public.assessments a left join public.grades g on g.assessment_id = a.id and g.student_id = p_student where a.course_id = c.id) r
$$;
-- A formação só conclui quando todas as disciplinas publicadas foram concluídas.
create function app.program_result(p_program uuid, p_student uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when count(*) = 0 then 'cursando'
    when bool_and(s in ('aprovado', 'concluido')) then 'concluido'
    when bool_or(s = 'recuperacao') then 'recuperacao'
    else 'cursando' end
  from (select app.course_result(c, p_student) ->> 'status' as s from public.courses c where c.program_id = p_program and c.published) x
$$;

create function public.course_results(p_course uuid) returns table (student uuid, average numeric, status text)
language plpgsql stable security definer set search_path = '' as $$
declare c public.courses;
begin
  select * into c from public.courses where id = p_course;
  perform app.require_teacher(c.organization_id);
  return query select cs.student_id, (r.j ->> 'average')::numeric, r.j ->> 'status'
    from public.course_students cs cross join lateral (select app.course_result(c, cs.student_id) as j) r where cs.course_id = p_course;
end $$;

-- O boletim da formação: uma linha por aluno e disciplina.
create function public.program_results(p_program uuid) returns table (student uuid, course uuid, average numeric, status text, final text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.programs where id = p_program));
  return query select ps.student_id, c.id, (r.j ->> 'average')::numeric, r.j ->> 'status', f.final
    from public.program_students ps
    cross join lateral (select app.program_result(p_program, ps.student_id) as final) f
    left join public.courses c on c.program_id = p_program and c.published
    left join lateral (select app.course_result(c, ps.student_id) as j) r on c.id is not null
    where ps.program_id = p_program;
end $$;

-- Para a ficha da pessoa: o que ela estuda e a situação. Sem notas e sem conversas.
create function public.person_courses(p_person uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare p public.people;
begin
  select * into p from public.people where id = p_person;
  if p.id is null or not coalesce((app.is_admin(p.organization_id) and app.in_scope(p.unit_id)) or p.id in (select app.visible_people()), false) then return '[]'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('title', c.title, 'program', g.title, 'status', app.course_result(c, s.id) ->> 'status',
      'lessons', (select count(*) from public.lessons where course_id = c.id),
      'seen', (select count(*) from public.lesson_views v join public.lessons l on l.id = v.lesson_id where l.course_id = c.id and v.student_id = s.id))
      order by g.title nulls last, c.program_position, c.created_at), '[]')
    from public.students s join public.course_students cs on cs.student_id = s.id join public.courses c on c.id = cs.course_id and c.published
    left join public.programs g on g.id = c.program_id where s.person_id = p.id);
end $$;

-- ---------------------------------------------------------------- formações
-- Quem está na formação entra em todas as disciplinas, também nas criadas depois.
create function app.sync_program(p_program uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.course_students (course_id, student_id, organization_id)
  select c.id, ps.student_id, c.organization_id from public.courses c join public.program_students ps on ps.program_id = c.program_id
  where c.program_id = p_program on conflict do nothing
$$;

create function public.save_program(p_id uuid, p_org uuid, p_title text, p_description text, p_enrollment boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid := p_org; v_base text; v_slug text; v_id uuid; n integer := 1; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select organization_id into v_org from public.programs where id = p_id; end if;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome da formação.'; end if;
  if p_id is not null then
    update public.programs set title = v_title, description = nullif(trim(p_description), ''), enrollment = coalesce(p_enrollment, false) where id = p_id;
    return p_id;
  end if;
  v_base := app.new_slug(v_title);
  if length(v_base) < 2 then v_base := 'formacao'; end if;
  v_slug := v_base;
  perform pg_advisory_xact_lock(hashtext('save_program'));
  while exists (select 1 from public.programs where organization_id = v_org and slug = v_slug) loop n := n + 1; v_slug := v_base || '-' || n; end loop;
  insert into public.programs (organization_id, slug, title, description, enrollment, created_by)
  values (v_org, v_slug, v_title, nullif(trim(p_description), ''), coalesce(p_enrollment, false), auth.uid()) returning id into v_id;
  return v_id;
end $$;

create function public.publish_program(p_id uuid, p_published boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.programs where id = p_id));
  if p_published and not exists (select 1 from public.courses where program_id = p_id and published) then
    raise exception 'Publique pelo menos uma disciplina antes.';
  end if;
  update public.programs set published = coalesce(p_published, false) where id = p_id;
end $$;

create function public.delete_program(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.programs where id = p_id));
  if exists (select 1 from public.program_students where program_id = p_id) then raise exception 'Esta formação tem alunos. Tire do site em vez de apagar.'; end if;
  if exists (select 1 from public.courses where program_id = p_id) then raise exception 'Apague ou tire as disciplinas desta formação antes.'; end if;
  delete from public.programs where id = p_id;
end $$;

create function public.move_discipline(p_id uuid, p_up boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.courses; o public.courses;
begin
  select * into c from public.courses where id = p_id;
  perform app.require_teacher(c.organization_id);
  perform 1 from public.programs where id = c.program_id for update;
  select * into c from public.courses where id = p_id;
  if p_up then select * into o from public.courses where program_id = c.program_id and program_position < c.program_position order by program_position desc limit 1;
  else select * into o from public.courses where program_id = c.program_id and program_position > c.program_position order by program_position limit 1; end if;
  if o.id is null then return; end if;
  update public.courses set program_position = case id when c.id then o.program_position else c.program_position end where id in (c.id, o.id);
end $$;

drop function public.save_course(uuid, uuid, text, text, text, boolean, boolean);
create function public.save_course(p_id uuid, p_org uuid, p_title text, p_description text, p_teacher text, p_enrollment boolean, p_open_lessons boolean,
  p_program uuid default null, p_passing numeric default null, p_finished boolean default false) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_org; v_old uuid; v_base text; v_slug text; v_id uuid := p_id; n integer := 1;
  v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select organization_id, program_id into v_org, v_old from public.courses where id = p_id for update; end if;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome do curso.'; end if;
  if p_passing not between 0 and 10 then raise exception 'A média mínima vai de 0 a 10.'; end if;
  if p_program is not null then
    perform 1 from public.programs where id = p_program and organization_id = v_org for update;
    if not found then raise exception 'Formação não encontrada.'; end if;
  end if;
  if p_id is null then
    v_base := trim(both '-' from left(regexp_replace(translate(lower(v_title), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+', '-', 'g'), 60));
    if length(v_base) < 2 then v_base := 'curso'; end if;
    v_slug := v_base;
    perform pg_advisory_xact_lock(hashtext('save_course'));
    while exists (select 1 from public.courses where organization_id = v_org and slug = v_slug) loop n := n + 1; v_slug := v_base || '-' || n; end loop;
    insert into public.courses (organization_id, slug, title, created_by) values (v_org, v_slug, v_title, auth.uid()) returning id into v_id;
  end if;
  update public.courses set title = v_title, description = nullif(trim(p_description), ''), teacher = nullif(trim(p_teacher), ''),
    enrollment = coalesce(p_enrollment, false), open_lessons = coalesce(p_open_lessons, false), passing_grade = p_passing, finished = coalesce(p_finished, false)
  where id = v_id;
  if p_program is distinct from v_old then
    update public.courses set program_id = p_program,
      program_position = case when p_program is null then 0 else (select coalesce(max(program_position), 0) + 1 from public.courses where program_id = p_program) end
    where id = v_id;
    perform app.sync_program(p_program);
  end if;
  return v_id;
end $$;

-- Só apaga o que ninguém usou. A disciplina recebe os alunos sozinha, então nela conta o que eles fizeram.
create or replace function public.delete_course(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.courses;
begin
  select * into c from public.courses where id = p_id;
  perform app.require_teacher(c.organization_id);
  if exists (select 1 from public.course_students cs where cs.course_id = p_id
      and not exists (select 1 from public.program_students ps where ps.program_id = c.program_id and ps.student_id = cs.student_id))
    or exists (select 1 from public.lesson_views v join public.lessons l on l.id = v.lesson_id where l.course_id = p_id)
    or exists (select 1 from public.lesson_messages m join public.lessons l on l.id = m.lesson_id where l.course_id = p_id)
    or exists (select 1 from public.grades g join public.assessments a on a.id = g.assessment_id where a.course_id = p_id) then
    raise exception 'Este curso tem alunos. Tire do site em vez de apagar.';
  end if;
  delete from public.courses where id = p_id;
end $$;

-- O conteúdo pode ser só um arquivo, que chega depois de a aula existir. A tela confere se não ficou vazia.
create or replace function public.save_lesson(p_id uuid, p_course uuid, p_title text, p_body text, p_video text, p_material text, p_release date) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_course uuid := p_course; v_org uuid; v_id uuid := p_id; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select course_id into v_course from public.lessons where id = p_id; end if;
  select organization_id into v_org from public.courses where id = v_course for update;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 120 then raise exception 'Informe o nome da aula.'; end if;
  if p_id is not null then
    update public.lessons set title = v_title, body = nullif(trim(p_body), ''), video_id = nullif(p_video, ''), material_url = nullif(p_material, ''), release_on = p_release
    where id = p_id;
  else
    insert into public.lessons (organization_id, course_id, position, title, body, video_id, material_url, release_on)
    values (v_org, v_course, (select coalesce(max(position), 0) + 1 from public.lessons where course_id = v_course),
      v_title, nullif(trim(p_body), ''), nullif(p_video, ''), nullif(p_material, ''), p_release) returning id into v_id;
  end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------- inscrições
create function app.find_student(p_org uuid, p_name text, p_phone text, out student uuid, out created boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_phone text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if length(v_name) not between 2 and 120 then raise exception 'Escreva o nome.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Confira o WhatsApp, com o DDD.'; end if;
  insert into public.students (organization_id, full_name, phone) values (p_org, v_name, v_phone)
  on conflict (organization_id, phone, split_part(lower(full_name), ' ', 1)) do nothing returning id into student;
  created := student is not null;
  if not created then
    select id into student from public.students where organization_id = p_org and phone = v_phone
      and split_part(lower(full_name), ' ', 1) = split_part(lower(v_name), ' ', 1);
  end if;
end $$;

create or replace function app.enroll(p_course public.courses, p_name text, p_phone text, out student uuid, out created boolean)
language plpgsql security definer set search_path = '' as $$
begin
  if p_course.program_id is not null then raise exception 'Esta disciplina faz parte de uma formação. A inscrição é na formação.'; end if;
  select f.student, f.created into student, created from app.find_student(p_course.organization_id, p_name, p_phone) f;
  insert into public.course_students (course_id, student_id, organization_id) values (p_course.id, student, p_course.organization_id) on conflict do nothing;
end $$;

create function app.join_program(p_program uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.program_students (program_id, student_id, organization_id) select p_program, p_student, organization_id from public.programs where id = p_program on conflict do nothing;
  perform app.sync_program(p_program);
end $$;

create function public.add_program_student(p_program uuid, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_student uuid;
begin
  select organization_id into v_org from public.programs where id = p_program;
  perform app.require_teacher(v_org);
  if not coalesce(p_consent, false) then raise exception 'Confirme que a pessoa autorizou o cadastro.'; end if;
  select f.student into v_student from app.find_student(v_org, p_name, p_phone) f;
  perform app.join_program(p_program, v_student);
  return v_student;
end $$;

create function app.leave_course(p_course uuid, p_student uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.grades g using public.assessments a where a.id = g.assessment_id and a.course_id = p_course and g.student_id = p_student;
  delete from public.lesson_views v using public.lessons l where l.id = v.lesson_id and l.course_id = p_course and v.student_id = p_student;
  delete from public.lesson_messages m using public.lessons l where l.id = m.lesson_id and l.course_id = p_course and m.student_id = p_student;
  delete from public.course_students where course_id = p_course and student_id = p_student;
$$;
-- Sem curso nem formação, o cadastro do aluno também some.
create function app.forget_student(p_student uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.students s where s.id = p_student and not exists (select 1 from public.course_students where student_id = p_student)
    and not exists (select 1 from public.program_students where student_id = p_student)
$$;

create or replace function public.remove_student(p_course uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.course_students where course_id = p_course and student_id = p_student));
  if exists (select 1 from public.program_students ps join public.courses c on c.program_id = ps.program_id where c.id = p_course and ps.student_id = p_student) then
    raise exception 'Este aluno está na formação inteira. Tire da formação.';
  end if;
  perform app.leave_course(p_course, p_student);
  perform app.forget_student(p_student);
end $$;

create function public.remove_program_student(p_program uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.program_students where program_id = p_program and student_id = p_student));
  delete from public.program_students where program_id = p_program and student_id = p_student;
  perform app.leave_course(c.id, p_student) from public.courses c where c.program_id = p_program;
  perform app.forget_student(p_student);
end $$;

-- ---------------------------------------------------------------- notas com comentário
-- p_grades: [{"student": "...", "grade": 8.5, "comment": "..."}]. Nota nula apaga a que havia.
create or replace function public.save_grades(p_assessment uuid, p_grades jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.assessments; g record; v_comment text;
begin
  select * into a from public.assessments where id = p_assessment for update;
  perform app.require_teacher(a.organization_id);
  for g in select * from jsonb_to_recordset(p_grades) as x(student uuid, grade numeric, comment text) loop
    v_comment := nullif(trim(g.comment), '');
    if not exists (select 1 from public.course_students where course_id = a.course_id and student_id = g.student) then raise exception 'Um dos alunos não está neste curso.'; end if;
    if g.grade is null then
      if v_comment is not null then raise exception 'Coloque a nota junto do comentário.'; end if;
      delete from public.grades where assessment_id = a.id and student_id = g.student;
    elsif g.grade < 0 or g.grade > a.max_grade then
      raise exception 'As notas desta avaliação vão de 0 a %.', replace(trim_scale(a.max_grade)::text, '.', ',');
    elsif length(v_comment) > 500 then raise exception 'O comentário vai até 500 letras.';
    else
      insert into public.grades (assessment_id, student_id, grade, comment, updated_by) values (a.id, g.student, g.grade, v_comment, auth.uid())
      on conflict (assessment_id, student_id) do update set grade = excluded.grade, comment = excluded.comment, updated_at = now(), updated_by = excluded.updated_by
      where (grades.grade, grades.comment) is distinct from (excluded.grade, excluded.comment);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- perguntas e respostas
create function public.answer_student(p_lesson uuid, p_student uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_body text := trim(coalesce(p_body, ''));
begin
  select l.organization_id into v_org from public.lessons l join public.course_students cs on cs.course_id = l.course_id and cs.student_id = p_student where l.id = p_lesson;
  perform app.require_teacher(v_org);
  if length(v_body) not between 1 and 3000 then raise exception 'Escreva a resposta, com até 3.000 letras.'; end if;
  update public.lesson_messages set done = true where lesson_id = p_lesson and student_id = p_student and not from_team;
  insert into public.lesson_messages (organization_id, lesson_id, student_id, from_team, body, created_by) values (v_org, p_lesson, p_student, true, v_body, auth.uid());
end $$;

-- Quando não precisa de resposta, como um "obrigado".
create function public.dismiss_question(p_lesson uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.lessons where id = p_lesson));
  update public.lesson_messages set done = true where lesson_id = p_lesson and student_id = p_student and not from_team;
end $$;

-- A aula, se estiver liberada para o dono do link.
create function app.student_lesson(p_token uuid, p_lesson uuid, out student uuid, out org uuid)
language sql stable security definer set search_path = '' as $$
  select s.id, s.organization_id from public.students s
    join public.course_students cs on cs.student_id = s.id
    join public.courses c on c.id = cs.course_id and c.published
    join public.lessons l on l.course_id = c.id and l.id = p_lesson and (l.release_on is null or l.release_on <= app.org_today(l.organization_id))
  where s.token = p_token
$$;

create function public.ask_teacher(p_token uuid, p_lesson uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare r record; v_body text := trim(coalesce(p_body, ''));
begin
  select * into r from app.student_lesson(p_token, p_lesson);
  if r.student is null then raise exception 'Esta aula não está liberada para você.'; end if;
  if length(v_body) not between 1 and 3000 then raise exception 'Escreva a mensagem, com até 3.000 letras.'; end if;
  perform 1 from public.students where id = r.student for update;
  if (select count(*) from public.lesson_messages where student_id = r.student and not from_team and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'Você mandou muitas mensagens agora. Tente de novo mais tarde.';
  end if;
  insert into public.lesson_messages (organization_id, lesson_id, student_id, from_team, body) values (r.org, p_lesson, r.student, false, v_body);
end $$;

create function public.read_answers(p_token uuid, p_lesson uuid) returns void
language sql security definer set search_path = '' as $$
  update public.lesson_messages m set done = true from public.students s
  where s.token = p_token and m.student_id = s.id and m.lesson_id = p_lesson and m.from_team and not m.done
$$;

alter table public.notices_off drop constraint notices_off_kind_check;
alter table public.notices_off add constraint notices_off_kind_check check (kind in ('arca_antes', 'arca_depois', 'arcas_semana', 'visitante_novo', 'visitante_responsavel',
  'visitante_prazo', 'encaminhamento', 'escala_servir', 'escala_recusa', 'escala_pendente', 'evento_vespera', 'ensinai_inscricao', 'ensinai_pergunta', 'contas_vencer', 'despesa_aprovar'));

-- Os celulares da equipe do Ensinai, para o aviso de aluno novo (p_kind = ensinai_inscricao) ou de pergunta.
create function public.ensinai_devices(p_kind text) returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select v.* from public.sectors s cross join lateral public.sector_notice_devices(s.id, p_kind) v
  where s.slug = 'ensinai' and s.organization_id = (select o.id from public.organizations o order by o.created_at limit 1)
$$;

-- ---------------------------------------------------------------- site e portal
create or replace function app.course_lessons(p_course public.courses, p_full boolean, p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(
    jsonb_build_object('id', l.id, 'title', l.title, 'release_on', case when l.release_on > d.today then l.release_on end)
    || case when p_full and (l.release_on is null or l.release_on <= d.today)
      then jsonb_build_object('body', l.body, 'video', l.video_id, 'material', l.material_url,
        'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'name', f.name) order by f.created_at), '[]') from public.lesson_files f where f.lesson_id = l.id),
        'chat', (select coalesce(jsonb_agg(jsonb_build_object('team', m.from_team, 'body', m.body, 'at', m.created_at) order by m.created_at), '[]') from public.lesson_messages m where m.lesson_id = l.id and m.student_id = p_student),
        'answered', exists (select 1 from public.lesson_messages m where m.lesson_id = l.id and m.student_id = p_student and m.from_team and not m.done),
        'seen', exists (select 1 from public.lesson_views v where v.lesson_id = l.id and v.student_id = p_student))
      else '{}' end
    order by l.position), '[]')
  from public.lessons l cross join (select app.org_today(p_course.organization_id) as today) d where l.course_id = p_course.id
$$;

create or replace function app.public_course(c public.courses) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('slug', c.slug, 'title', c.title, 'description', c.description, 'teacher', c.teacher,
    'enrollment', c.enrollment and c.program_id is null, 'open', c.open_lessons, 'lessons', (select count(*) from public.lessons where course_id = c.id),
    'program', (select jsonb_build_object('slug', g.slug, 'title', g.title) from public.programs g where g.id = c.program_id and g.published))
$$;

create function app.public_program(g public.programs) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('kind', 'formacao', 'slug', g.slug, 'title', g.title, 'description', g.description, 'enrollment', g.enrollment, 'open', false, 'teacher', null,
    'lessons', (select count(*) from public.lessons l join public.courses c on c.id = l.course_id where c.program_id = g.id and c.published),
    'disciplines', (select count(*) from public.courses c where c.program_id = g.id and c.published))
$$;

-- As formações primeiro, depois os cursos avulsos. A disciplina aparece dentro da formação.
create or replace function public.public_courses() returns jsonb
language sql stable security definer set search_path = '' as $$
  with org as (select id from public.organizations order by created_at limit 1), items as (
    select 0 as kind, g.created_at, app.public_program(g) as j from public.programs g join org on org.id = g.organization_id where g.published and g.enrollment
    union all
    select 1, c.created_at, app.public_course(c) from public.courses c join org on org.id = c.organization_id
    where c.published and c.program_id is null and (c.enrollment or c.open_lessons))
  select coalesce(jsonb_agg(j order by kind, created_at desc), '[]') from items
$$;

create function public.program_by_slug(p_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select app.public_program(g) || jsonb_build_object('list', (select coalesce(jsonb_agg(app.public_course(c) order by c.program_position), '[]') from public.courses c where c.program_id = g.id and c.published))
  from public.programs g where g.slug = p_slug and g.published and g.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

-- Como na inscrição do curso, quem já era aluno não recebe o link de novo.
create function public.enroll_in_program(p_slug text, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare g public.programs; r record;
begin
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para se inscrever.'; end if;
  select * into g from public.programs where slug = p_slug and published
    and organization_id = (select id from public.organizations order by created_at limit 1) for update;
  if g.id is null or not g.enrollment then raise exception 'As inscrições desta formação estão encerradas.'; end if;
  if (select count(*) from public.program_students where program_id = g.id and created_at > now() - interval '1 hour') >= 300 then
    raise exception 'Recebemos muitas inscrições agora. Tente de novo daqui a pouco.';
  end if;
  select * into r from app.find_student(g.organization_id, p_name, p_phone);
  perform app.join_program(g.id, r.student);
  return case when r.created then (select token from public.students where id = r.student) end;
end $$;

create or replace function public.student_portal(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', s.full_name,
    'programs', (select coalesce(jsonb_agg(jsonb_build_object('slug', g.slug, 'title', g.title, 'status', app.program_result(g.id, s.id)) order by ps.created_at desc), '[]')
      from public.program_students ps join public.programs g on g.id = ps.program_id where ps.student_id = s.id),
    'courses', (select coalesce(jsonb_agg(app.public_course(c) || jsonb_build_object(
        'in', (select g.slug from public.programs g join public.program_students ps on ps.program_id = g.id and ps.student_id = s.id where g.id = c.program_id),
        'list', app.course_lessons(c, true, s.id),
        'result', app.course_result(c, s.id) || jsonb_build_object('passing', c.passing_grade),
        'grades', (select coalesce(jsonb_agg(jsonb_build_object('title', a.title, 'max', a.max_grade, 'grade', g.grade, 'comment', g.comment) order by a.created_at), '[]')
          from public.assessments a left join public.grades g on g.assessment_id = a.id and g.student_id = s.id where a.course_id = c.id))
        order by c.program_position, cs.created_at desc), '[]')
      from public.course_students cs join public.courses c on c.id = cs.course_id where cs.student_id = s.id and c.published),
    'others', (select coalesce(jsonb_agg(x.j order by x.kind, x.created_at desc), '[]') from (
      select 0 as kind, g.created_at, app.public_program(g) as j from public.programs g where g.organization_id = s.organization_id and g.published and g.enrollment
        and not exists (select 1 from public.program_students ps where ps.program_id = g.id and ps.student_id = s.id)
      union all
      select 1, c.created_at, app.public_course(c) from public.courses c where c.organization_id = s.organization_id and c.published and c.enrollment and c.program_id is null
        and not exists (select 1 from public.course_students cs where cs.course_id = c.id and cs.student_id = s.id)) x))
  from public.students s where s.token = p_token
$$;

create or replace function public.student_enroll(p_token uuid, p_slug text) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.students; c public.courses;
begin
  select * into s from public.students where token = p_token;
  select * into c from public.courses where organization_id = s.organization_id and slug = p_slug and published and enrollment and program_id is null;
  if c.id is null then raise exception 'As inscrições deste curso estão encerradas.'; end if;
  insert into public.course_students (course_id, student_id, organization_id) values (c.id, s.id, s.organization_id) on conflict do nothing;
end $$;
create function public.student_join_program(p_token uuid, p_slug text) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.students; v_id uuid;
begin
  select * into s from public.students where token = p_token;
  select id into v_id from public.programs where organization_id = s.organization_id and slug = p_slug and published and enrollment;
  if v_id is null then raise exception 'As inscrições desta formação estão encerradas.'; end if;
  perform app.join_program(v_id, s.id);
end $$;

-- O caminho do arquivo, se a aula estiver liberada para quem pediu.
create function public.student_file(p_token uuid, p_file uuid) returns table (path text, name text)
language sql stable security definer set search_path = '' as $$
  select f.path, f.name from public.lesson_files f cross join lateral app.student_lesson(p_token, f.lesson_id) r where f.id = p_file and r.student is not null
$$;
create function public.open_file(p_slug text, p_file uuid) returns table (path text, name text)
language sql stable security definer set search_path = '' as $$
  select f.path, f.name from public.lesson_files f join public.lessons l on l.id = f.lesson_id join public.courses c on c.id = l.course_id
  where f.id = p_file and c.slug = p_slug and c.published and c.open_lessons and (l.release_on is null or l.release_on <= app.org_today(l.organization_id))
    and c.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals', 'events', 'event_registrations', 'kids', 'kid_checkins',
        'courses', 'lessons', 'students', 'assessments', 'programs', 'lesson_files'))
);

-- ---------------------------------------------------------------- permissões
revoke execute on function
  app.person_of_student(uuid, text, text), app.link_new_student(), app.link_new_person(), app.course_result(public.courses, uuid), app.program_result(uuid, uuid), app.sync_program(uuid),
  app.find_student(uuid, text, text), app.join_program(uuid, uuid), app.leave_course(uuid, uuid), app.forget_student(uuid), app.student_lesson(uuid, uuid), app.public_program(public.programs),
  public.add_lesson_file(uuid, text, text), public.delete_lesson_file(uuid), public.link_student(uuid, uuid), public.course_results(uuid), public.program_results(uuid), public.person_courses(uuid),
  public.save_program(uuid, uuid, text, text, boolean), public.publish_program(uuid, boolean), public.delete_program(uuid), public.move_discipline(uuid, boolean),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean, uuid, numeric, boolean), public.add_program_student(uuid, text, text, boolean), public.remove_program_student(uuid, uuid),
  public.answer_student(uuid, uuid, text), public.dismiss_question(uuid, uuid),
  public.ask_teacher(uuid, uuid, text), public.read_answers(uuid, uuid), public.ensinai_devices(text), public.program_by_slug(text), public.enroll_in_program(text, text, text, boolean),
  public.student_join_program(uuid, text), public.student_file(uuid, uuid), public.open_file(text, uuid)
  from public, anon, authenticated;
grant execute on function
  public.add_lesson_file(uuid, text, text), public.delete_lesson_file(uuid), public.link_student(uuid, uuid), public.course_results(uuid), public.program_results(uuid), public.person_courses(uuid),
  public.save_program(uuid, uuid, text, text, boolean), public.publish_program(uuid, boolean), public.delete_program(uuid), public.move_discipline(uuid, boolean),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean, uuid, numeric, boolean), public.add_program_student(uuid, text, text, boolean), public.remove_program_student(uuid, uuid),
  public.answer_student(uuid, uuid, text), public.dismiss_question(uuid, uuid) to authenticated;
grant execute on function
  public.ask_teacher(uuid, uuid, text), public.read_answers(uuid, uuid), public.ensinai_devices(text), public.program_by_slug(text), public.enroll_in_program(text, text, text, boolean),
  public.student_join_program(uuid, text), public.student_file(uuid, uuid), public.open_file(text, uuid) to service_role;

commit;
