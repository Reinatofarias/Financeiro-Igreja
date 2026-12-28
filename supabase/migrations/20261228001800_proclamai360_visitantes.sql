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
