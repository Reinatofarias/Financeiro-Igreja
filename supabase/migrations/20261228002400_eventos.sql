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
