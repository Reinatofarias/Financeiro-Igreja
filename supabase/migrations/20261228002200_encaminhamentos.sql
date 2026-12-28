-- Proclamai360: encaminhar uma pessoa para um setor.
-- Quem cuida da pessoa pede ajuda a um setor (aconselhamento, oração, ensino, voluntariado) e acompanha a resposta.
-- O setor vê a pessoa enquanto o pedido está aberto. No Libertai fica só a data e quem atendeu, nunca o assunto.

create table public.sector_referrals (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  sector_id uuid not null,
  person_id uuid not null,
  status text not null default 'aberto' check (status in ('aberto', 'atendendo', 'concluido', 'cancelado')),
  note text check (length(note) <= 400),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  taken_at timestamptz,                                       -- quando o setor atendeu
  taken_by uuid references auth.users (id) on delete set null, -- e quem
  closed_at timestamptz,
  foreign key (organization_id, sector_id) references public.sectors (organization_id, id) on delete cascade,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade,
  constraint sector_referrals_closed check ((status in ('concluido', 'cancelado')) = (closed_at is not null))
);
create unique index sector_referrals_open_unique on public.sector_referrals (sector_id, person_id) where closed_at is null;
create index sector_referrals_person_idx on public.sector_referrals (person_id);

alter table public.sector_referrals enable row level security;
revoke all on public.sector_referrals from anon, authenticated;
grant select on public.sector_referrals to authenticated;
-- Vê quem cuida do setor e quem encaminhou.
create policy sector_referrals_select on public.sector_referrals for select to authenticated
  using (app.leads_sector(sector_id)
    or (created_by = auth.uid() and app.in_church(organization_id) and app.mfa_satisfied(organization_id)));

create or replace function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
  union
  select p.id from public.people p join public.access_grants g on g.organization_id = p.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor' and app.mfa_satisfied(g.organization_id)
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
  select ap.person_id from public.ark_people ap
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
      and app.mfa_satisfied(g.organization_id)
  union
  select j.person_id from public.visitor_journeys j
    where app.follows_journey(j.organization_id, j.owner_id, j.ark_id, j.closed_at is null)
$$;

create function public.refer_person(p_sector uuid, p_person uuid, p_note text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_id uuid; s public.sectors; v_note text := nullif(trim(coalesce(p_note, '')), '');
begin
  select * into s from public.sectors where id = p_sector and is_active;
  if s.id is null or not app.in_church(s.organization_id) or not app.mfa_satisfied(s.organization_id)
    or not exists (select 1 from public.people p where p.id = p_person and p.organization_id = s.organization_id and p.is_active
      and (app.is_admin(s.organization_id) or p.id in (select app.visible_people()))) then
    raise exception 'Você não cuida desta pessoa.' using errcode = '42501';
  end if;
  if length(v_note) > 400 then raise exception 'O recado passou de 400 letras.'; end if;
  if s.slug = 'libertai' and v_note is not null then
    raise exception 'No Libertai não se escreve o assunto. Converse direto com quem vai atender.';
  end if;
  if exists (select 1 from public.sector_referrals where sector_id = p_sector and person_id = p_person and closed_at is null) then
    raise exception 'Esta pessoa já foi encaminhada para este setor.';
  end if;
  insert into public.sector_referrals (organization_id, sector_id, person_id, note, created_by)
  values (s.organization_id, s.id, p_person, v_note, auth.uid()) returning id into v_id;
  return v_id;
end $$;

-- 'atendendo' e 'concluido': quem cuida do setor. 'cancelado': quem encaminhou, enquanto ninguém atendeu, ou o setor.
create function public.move_referral(p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare r public.sector_referrals; v_leads boolean;
begin
  select * into r from public.sector_referrals where id = p_id for update;
  v_leads := coalesce(app.leads_sector(r.sector_id), false);
  if r.id is null or not (v_leads or (p_status = 'cancelado' and r.status = 'aberto' and r.created_by = auth.uid()
      and app.in_church(r.organization_id) and app.mfa_satisfied(r.organization_id))) then
    raise exception 'Você não cuida deste setor.' using errcode = '42501';
  end if;
  if r.closed_at is not null then raise exception 'Este encaminhamento já foi encerrado.'; end if;
  if p_status is null or p_status not in ('atendendo', 'concluido', 'cancelado') then raise exception 'Situação inválida.'; end if;
  update public.sector_referrals set status = p_status,
    taken_at = case when p_status = 'cancelado' then taken_at else coalesce(taken_at, now()) end,
    taken_by = case when p_status = 'cancelado' then taken_by else coalesce(taken_by, auth.uid()) end,
    closed_at = case when p_status = 'atendendo' then null else now() end
  where id = p_id;
end $$;

-- Celulares de quem cuida do setor, para o servidor avisar que alguém chegou.
create function public.push_devices_of_sector(p_sector uuid) returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select distinct d.endpoint, d.p256dh, d.auth from public.push_devices d
  join public.access_grants g on g.user_id = d.user_id
  where g.sector_id = p_sector and g.level = 'lider_setor' and g.revoked_at is null
$$;

revoke execute on function public.refer_person(uuid, uuid, text), public.move_referral(uuid, text), public.push_devices_of_sector(uuid) from public, anon, authenticated;
grant execute on function public.refer_person(uuid, uuid, text), public.move_referral(uuid, text) to authenticated;
grant execute on function public.push_devices_of_sector(uuid) to service_role;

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
    else p_row
  end
$$;
create trigger audit_sector_referrals after insert or update or delete on public.sector_referrals for each row execute function app.audit();
alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals'))
);
