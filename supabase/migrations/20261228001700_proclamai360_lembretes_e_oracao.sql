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
