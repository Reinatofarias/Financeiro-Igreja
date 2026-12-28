-- Mudar o nível de quem já tem acesso, em um passo só, inclusive para administrador.

-- O administrador agora escolhe quantas pessoas administram. Os gatilhos continuam no lugar, sem limite.
create or replace function app.limit_admins() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  return new;
end $$;

-- Troca um acesso por outro. p_grant é o acesso de líder que sai; sem ele, sai o perfil de administração ou do financeiro.
-- p_keep mantém também o acesso atual (ex.: o tesoureiro que passa a liderar uma arca).
create function public.change_access(
  p_org uuid, p_user uuid, p_grant uuid, p_level text,
  p_sector uuid default null, p_ark uuid default null, p_helper boolean default false, p_keep boolean default false
) returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_email text; v_name text; v_role public.member_role; v_finance boolean := p_level in ('admin', 'tesoureiro', 'operador', 'aprovador', 'auditor', 'lideranca');
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  -- Quem pede continua administrador: assim a igreja nunca fica sem nenhum.
  if p_user = auth.uid() then
    raise exception 'Você não pode mudar o seu próprio nível. Peça a outro administrador.' using errcode = '42501';
  end if;
  perform 1 from public.organizations where id = p_org for update;
  select lower(email) into v_email from auth.users where id = p_user;

  if p_grant is not null then
    perform 1 from public.access_grants where id = p_grant and organization_id = p_org and user_id = p_user and revoked_at is null;
    if not found then raise exception 'Este acesso não existe mais. Atualize a página.'; end if;
    if not p_keep then update public.access_grants set revoked_at = now() where id = p_grant; end if;
  else
    select role into v_role from public.memberships where organization_id = p_org and user_id = p_user and is_active;
    if v_role is null and not exists (
      select 1 from public.invitations where organization_id = p_org and email = v_email and accepted_at is null and revoked_at is null) then
      raise exception 'Este acesso não existe mais. Atualize a página.';
    end if;
    if v_role::text = p_level then raise exception 'Esta pessoa já tem este nível.'; end if;
    if not v_finance and not p_keep then
      update public.memberships set is_active = false where organization_id = p_org and user_id = p_user;
    end if;
  end if;

  -- Um convite ainda aberto voltaria a pôr o perfil antigo no próximo login.
  if v_finance or (p_grant is null and not p_keep) then
    update public.invitations set revoked_at = now()
    where organization_id = p_org and email = v_email and accepted_at is null and revoked_at is null;
  end if;

  if v_finance then
    insert into public.memberships (organization_id, user_id, role, created_by)
    values (p_org, p_user, p_level::public.member_role, auth.uid())
    on conflict (organization_id, user_id) do update set role = excluded.role, is_active = true;
  else
    select coalesce(nullif(trim(full_name), ''), v_email) into v_name from public.profiles where id = p_user;
    perform public.grant_access(p_org, p_user, coalesce(v_name, v_email), null, p_level, p_sector, p_ark, p_helper);
  end if;
end $$;
revoke all on function public.change_access(uuid, uuid, uuid, text, uuid, uuid, boolean, boolean) from public, anon;
grant execute on function public.change_access(uuid, uuid, uuid, text, uuid, uuid, boolean, boolean) to authenticated;
