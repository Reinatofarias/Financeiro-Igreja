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
