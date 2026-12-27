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
