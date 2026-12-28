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
