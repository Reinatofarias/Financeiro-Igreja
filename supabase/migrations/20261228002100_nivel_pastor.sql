-- Proclamai360: nível Pastor. Cuida de todas as pessoas, arcas, setores e visitantes.
-- Não cria usuários nem vê o financeiro. Não há limite de pastores.

alter table public.access_grants drop constraint access_grants_level_check;
alter table public.access_grants add constraint access_grants_level_check
  check (level in ('pastor', 'supervisor_arcas', 'lider_arca', 'lider_setor'));
alter table public.access_grants drop constraint access_grants_scope;
alter table public.access_grants add constraint access_grants_scope check (
  (level = 'lider_setor' and sector_id is not null and ark_id is null)
  or (level = 'lider_arca' and ark_id is not null and sector_id is null)
  or (level in ('pastor', 'supervisor_arcas') and ark_id is null and sector_id is null)
);

-- Quem cuida da igreja inteira: administradores e pastores.
create function app.oversees(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.is_admin(p_org) or (app.mfa_satisfied(p_org) and exists (
    select 1 from public.access_grants g
    where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null and g.level = 'pastor'))
$$;
revoke execute on function app.oversees(uuid) from public, anon;
grant execute on function app.oversees(uuid) to authenticated;

create or replace function app.leads_sector(p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.sectors s where s.id = p_sector and app.mfa_satisfied(s.organization_id) and (
      app.oversees(s.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and g.sector_id = s.id)))
$$;

create or replace function app.leads_ark(p_ark uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.arks a where a.id = p_ark and app.mfa_satisfied(a.organization_id) and (
      app.oversees(a.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.organization_id = a.organization_id
          and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = a.id)))))
$$;

create or replace function app.manages_visitors(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.oversees(p_org) or exists (
    select 1 from public.sectors s where s.organization_id = p_org and s.slug = 'consolidacao' and app.leads_sector(s.id))
$$;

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
  select ap.person_id from public.ark_people ap
    join public.access_grants g on g.organization_id = ap.organization_id
    where g.user_id = auth.uid() and g.revoked_at is null
      and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = ap.ark_id))
      and app.mfa_satisfied(g.organization_id)
  union
  select j.person_id from public.visitor_journeys j
    where app.follows_journey(j.organization_id, j.owner_id, j.ark_id, j.closed_at is null)
$$;

-- Só o administrador cria usuários; aqui muda apenas que Pastor, como Supervisor, não pertence a um grupo.
create or replace function public.grant_access(p_org uuid, p_user uuid, p_name text, p_phone text, p_level text, p_sector uuid default null, p_ark uuid default null, p_helper boolean default false)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid; v_id uuid; v_email text;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  select lower(email) into v_email from auth.users where id = p_user;
  if v_email is null then raise exception 'Login não encontrado.'; end if;
  if p_level in ('lider_setor', 'lider_arca') and not p_helper and exists (
    select 1 from public.access_grants g where g.organization_id = p_org and g.revoked_at is null and not g.is_helper
      and g.user_id <> p_user and g.level = p_level and coalesce(g.sector_id, g.ark_id) = coalesce(p_sector, p_ark)) then
    raise exception 'Já existe um líder aqui. Escolha Auxiliar ou use Tornar líder na lista de líderes.';
  end if;
  -- A mesma pessoa pode já estar no cadastro, com ou sem login.
  select id into v_person from public.people where organization_id = p_org and user_id = p_user;
  if v_person is null then
    select id into v_person from public.people where organization_id = p_org and user_id is null and email = v_email order by created_at limit 1;
  end if;
  if v_person is null then
    insert into public.people (organization_id, user_id, full_name, phone, email, consent_on, created_by)
    values (p_org, p_user, trim(p_name), v_phone, v_email, app.org_today(p_org), auth.uid()) returning id into v_person;
  else
    update public.people set user_id = p_user, phone = coalesce(v_phone, phone), is_active = true where id = v_person;
  end if;
  insert into public.access_grants (organization_id, user_id, person_id, level, sector_id, ark_id, is_helper, created_by)
  values (p_org, p_user, v_person, p_level, p_sector, p_ark, p_helper, auth.uid()) returning id into v_id;
  if p_level in ('lider_setor', 'lider_arca') then perform public.add_to_group(v_person, p_sector, p_ark); end if;
  return v_id;
end $$;

-- O pastor também cadastra pessoas sem escolher um grupo.
create or replace function public.save_person(
  p_org uuid, p_id uuid, p_name text, p_phone text, p_email text, p_birth date, p_kind text,
  p_guardian_name text, p_guardian_phone text, p_consent boolean, p_active boolean default true,
  p_sector uuid default null, p_ark uuid default null
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := p_id;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
  v_gphone text := nullif(regexp_replace(coalesce(p_guardian_phone, ''), '\D', '', 'g'), '');
  v_email text := nullif(lower(trim(coalesce(p_email, ''))), '');
  v_gname text := nullif(trim(coalesce(p_guardian_name, '')), '');
  v_today date := app.org_today(p_org);
begin
  if auth.uid() is null then raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000'; end if;
  if p_birth > v_today then raise exception 'A data de nascimento está no futuro.'; end if;
  if p_birth > v_today - interval '12 years' and (v_gname is null or v_gphone is null) then
    raise exception 'Para cadastrar uma criança, informe o nome e o telefone do responsável.';
  end if;

  if v_id is null then
    if not (app.oversees(p_org)
        or (p_sector is not null and app.leads_sector(p_sector) and exists (select 1 from public.sectors where id = p_sector and organization_id = p_org))
        or (p_ark is not null and app.leads_ark(p_ark) and exists (select 1 from public.arks where id = p_ark and organization_id = p_org))) then
      raise exception 'Você não cuida deste setor ou desta arca.' using errcode = '42501';
    end if;
    if not coalesce(p_consent, false) then
      raise exception 'Confirme que a pessoa autorizou o cadastro.';
    end if;
    insert into public.people (organization_id, full_name, phone, email, birth_date, kind, guardian_name, guardian_phone, consent_on, created_by)
    values (p_org, trim(p_name), v_phone, v_email, p_birth, p_kind, v_gname, v_gphone, v_today, auth.uid())
    returning id into v_id;
    if p_sector is not null or p_ark is not null then perform public.add_to_group(v_id, p_sector, p_ark); end if;
  else
    update public.people set full_name = trim(p_name), phone = v_phone, email = v_email, birth_date = p_birth, kind = p_kind,
      guardian_name = v_gname, guardian_phone = v_gphone,
      is_active = case when app.is_admin(p_org) then coalesce(p_active, true) else is_active end
    where id = v_id and organization_id = p_org and (app.is_admin(p_org) or id in (select app.visible_people()));
    if not found then raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501'; end if;
  end if;
  return v_id;
end $$;

create or replace function public.journey_owners(p_org uuid) returns table (user_id uuid, full_name text, area text)
language sql stable security definer set search_path = '' as $$
  select u.id, max(u.name), string_agg(distinct u.area, ', ') from (
    select g.user_id as id, p.full_name as name,
      case g.level when 'pastor' then 'pastor' when 'lider_arca' then 'arca ' || k.name when 'lider_setor' then s.name else 'supervisão de arcas' end as area
      from public.access_grants g join public.people p on p.id = g.person_id
      left join public.arks k on k.id = g.ark_id left join public.sectors s on s.id = g.sector_id
      where g.organization_id = p_org and g.revoked_at is null
    union all
    select m.user_id, pr.full_name, 'administração' from public.memberships m join public.profiles pr on pr.id = m.user_id
      where m.organization_id = p_org and m.is_active and m.role = 'admin'
  ) u where app.in_church(p_org) and app.mfa_satisfied(p_org) and u.name is not null
  group by u.id order by 2
$$;
