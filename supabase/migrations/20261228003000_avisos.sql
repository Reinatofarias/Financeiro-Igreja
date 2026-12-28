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
