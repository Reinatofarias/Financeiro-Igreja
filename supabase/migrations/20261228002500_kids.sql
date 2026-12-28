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
