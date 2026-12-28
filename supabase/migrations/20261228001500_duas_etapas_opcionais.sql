-- Entrada com e-mail e senha. A verificação em duas etapas passa a ser opção de cada pessoa, em Minha conta.
-- Continua obrigatória só para o administrador, enquanto a igreja exigir (organizations.require_mfa).
-- Quem ativou sempre precisa do código: sem isso, ter o autenticador não protegeria nada.

create function app.has_authenticator() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified')
$$;

create or replace function app.mfa_satisfied(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2'
    or (not app.has_authenticator() and (
      app.current_role_in(p_org) is distinct from 'admin'
      or not coalesce((select o.require_mfa from public.organizations o where o.id = p_org), true)))
$$;

-- As telas perguntam isto antes de abrir: falta o código (ou a ativação) para quem está logado?
create function public.my_mfa_pending() returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' and (
    app.has_authenticator() or exists (
      select 1 from public.memberships m join public.organizations o on o.id = m.organization_id
      where m.user_id = auth.uid() and m.is_active and m.role = 'admin' and o.require_mfa))
$$;
revoke all on function public.my_mfa_pending() from public, anon;
grant execute on function public.my_mfa_pending() to authenticated;

-- Só duas pessoas administram o sistema. Para trocar, primeiro muda-se o perfil de uma delas.
create function app.limit_admins() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_admins int;
begin
  -- Uma troca de cada vez por igreja, para dois pedidos ao mesmo tempo não passarem do limite.
  perform 1 from public.organizations where id = new.organization_id for update;
  select count(*) into v_admins from public.memberships m
    where m.organization_id = new.organization_id and m.role = 'admin' and m.is_active
      and (tg_table_name <> 'memberships' or m.id <> new.id);
  if tg_table_name = 'invitations' then
    v_admins := v_admins + (select count(*) from public.invitations i
      where i.organization_id = new.organization_id and i.role = 'admin' and i.id <> new.id
        and i.accepted_at is null and i.revoked_at is null);
  end if;
  if v_admins >= 2 then
    raise exception 'A igreja já tem dois administradores. Para trocar, mude antes o perfil de um deles.' using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger memberships_limit_admins before insert or update of role, is_active on public.memberships
  for each row when (new.role = 'admin' and new.is_active) execute function app.limit_admins();
create trigger invitations_limit_admins before insert on public.invitations
  for each row when (new.role = 'admin') execute function app.limit_admins();
revoke execute on function app.has_authenticator(), app.limit_admins() from public, anon, authenticated;
