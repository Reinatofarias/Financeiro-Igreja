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
