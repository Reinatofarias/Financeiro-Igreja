-- Verificação em duas etapas para todo mundo que entra no sistema, e não só administrador e tesoureiro.
-- Vale enquanto a igreja exigir (organizations.require_mfa). Antes do código, a pessoa só enxerga
-- o próprio acesso e o nome da igreja, que é o que a tela de entrada precisa para pedir a ativação.

create or replace function app.mfa_satisfied(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
    or not coalesce((select o.require_mfa from public.organizations o where o.id = p_org), true)
$$;

create or replace function app.leads_sector(p_sector uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.sectors s where s.id = p_sector and app.mfa_satisfied(s.organization_id) and (
      app.is_admin(s.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.level = 'lider_setor' and g.sector_id = s.id)))
$$;

create or replace function app.leads_ark(p_ark uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.arks a where a.id = p_ark and app.mfa_satisfied(a.organization_id) and (
      app.is_admin(a.organization_id) or exists (
        select 1 from public.access_grants g
        where g.user_id = auth.uid() and g.revoked_at is null and g.organization_id = a.organization_id
          and (g.level = 'supervisor_arcas' or (g.level = 'lider_arca' and g.ark_id = a.id)))))
$$;

create or replace function app.visible_people() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select p.id from public.people p where p.user_id = auth.uid()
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
$$;

create or replace function public.find_people(p_org uuid, p_query text)
returns table (id uuid, full_name text, phone_end text)
language plpgsql stable security definer set search_path = '' as $$
declare v_q text := replace(replace(replace(trim(p_query), '\', ''), '%', ''), '_', '');
begin
  if not (app.is_admin(p_org) or (app.mfa_satisfied(p_org) and exists (
    select 1 from public.access_grants g where g.organization_id = p_org and g.user_id = auth.uid() and g.revoked_at is null))) then
    raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501';
  end if;
  if length(v_q) < 3 then return; end if;
  return query
    select p.id, p.full_name, right(p.phone, 4) from public.people p
    where p.organization_id = p_org and p.is_active and p.full_name ilike '%' || v_q || '%'
    order by p.full_name limit 8;
end $$;

create or replace function public.church_leaders(p_org uuid)
returns table (level text, sector_id uuid, ark_id uuid, person_id uuid, full_name text)
language sql stable security definer set search_path = '' as $$
  select g.level, g.sector_id, g.ark_id, g.person_id, p.full_name
  from public.access_grants g join public.people p on p.id = g.person_id
  where g.organization_id = p_org and g.revoked_at is null and app.in_church(p_org) and app.mfa_satisfied(p_org)
  order by p.full_name
$$;
