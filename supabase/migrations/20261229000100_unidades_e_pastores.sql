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
