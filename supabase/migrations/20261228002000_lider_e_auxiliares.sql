-- Proclamai360: cada setor e cada arca tem um líder e, se quiser, auxiliares.
-- O auxiliar vê e organiza o mesmo que o líder; muda só quem responde pela área.

alter table public.access_grants add column is_helper boolean not null default false;
alter table public.access_grants add constraint access_grants_helper check (not is_helper or level in ('lider_setor', 'lider_arca'));

-- Se já houver mais de um líder na mesma área, o mais antigo fica e os outros viram auxiliares.
update public.access_grants g set is_helper = true
where g.revoked_at is null and g.level <> 'supervisor_arcas' and exists (
  select 1 from public.access_grants o
  where o.revoked_at is null and o.level = g.level and coalesce(o.sector_id, o.ark_id) = coalesce(g.sector_id, g.ark_id)
    and (o.created_at, o.id) < (g.created_at, g.id));
create unique index access_grants_one_leader on public.access_grants (coalesce(sector_id, ark_id))
  where revoked_at is null and not is_helper and level <> 'supervisor_arcas';

drop function public.church_leaders(uuid);
create function public.church_leaders(p_org uuid)
returns table (level text, sector_id uuid, ark_id uuid, person_id uuid, full_name text, is_helper boolean)
language sql stable security definer set search_path = '' as $$
  select g.level, g.sector_id, g.ark_id, g.person_id, p.full_name, g.is_helper
  from public.access_grants g join public.people p on p.id = g.person_id
  where g.organization_id = p_org and g.revoked_at is null and app.in_church(p_org) and app.mfa_satisfied(p_org)
  order by g.is_helper, p.full_name
$$;

drop function public.grant_access(uuid, uuid, text, text, text, uuid, uuid);
create function public.grant_access(p_org uuid, p_user uuid, p_name text, p_phone text, p_level text, p_sector uuid default null, p_ark uuid default null, p_helper boolean default false)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_person uuid; v_id uuid; v_email text;
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  select lower(email) into v_email from auth.users where id = p_user;
  if v_email is null then raise exception 'Login não encontrado.'; end if;
  if p_level <> 'supervisor_arcas' and not p_helper and exists (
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
  if p_level <> 'supervisor_arcas' then perform public.add_to_group(v_person, p_sector, p_ark); end if;
  return v_id;
end $$;

-- O auxiliar passa a ser o líder, e quem liderava continua como auxiliar.
create function public.make_leader(p_grant uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v public.access_grants;
begin
  select * into v from public.access_grants where id = p_grant and revoked_at is null;
  if v.id is null then raise exception 'Acesso não encontrado.'; end if;
  perform app.require(v.organization_id, array['admin']::public.member_role[]);
  if v.level = 'supervisor_arcas' then raise exception 'Este acesso não é de um setor nem de uma arca.'; end if;
  update public.access_grants set is_helper = true
  where revoked_at is null and not is_helper and id <> v.id and level = v.level and coalesce(sector_id, ark_id) = coalesce(v.sector_id, v.ark_id);
  update public.access_grants set is_helper = false where id = v.id;
end $$;

revoke execute on function
  public.church_leaders(uuid), public.grant_access(uuid, uuid, text, text, text, uuid, uuid, boolean), public.make_leader(uuid) from public, anon;
grant execute on function
  public.church_leaders(uuid), public.grant_access(uuid, uuid, text, text, text, uuid, uuid, boolean), public.make_leader(uuid) to authenticated;
