-- Minha conta: cada pessoa vê e corrige os próprios dados.
-- E-mail de entrada, situação na igreja e acessos continuam nas mãos de quem administra.

create function public.my_person(p_org uuid)
returns table (full_name text, phone text, birth_date date, kind text)
language sql stable security definer set search_path = '' as $$
  select coalesce(p.full_name, pr.full_name), p.phone, p.birth_date, p.kind
  from public.profiles pr
  left join public.people p on p.organization_id = p_org and p.user_id = pr.id
  where pr.id = auth.uid() and app.in_church(p_org) and app.mfa_satisfied(p_org)
$$;

create function public.save_my_data(p_org uuid, p_name text, p_phone text, p_birth date)
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := trim(coalesce(p_name, ''));
  v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
  v_today date := app.org_today(p_org);
  v_person uuid; v_email text;
begin
  if auth.uid() is null then raise exception 'Sessão expirada. Entre novamente.' using errcode = '28000'; end if;
  if not (app.in_church(p_org) and app.mfa_satisfied(p_org)) then
    raise exception 'Seu perfil não tem permissão para esta ação.' using errcode = '42501';
  end if;
  if length(v_name) not between 2 and 120 then raise exception 'Informe o nome completo.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Informe o telefone com DDD.'; end if;
  if p_birth > v_today or p_birth <= '1900-01-01' then raise exception 'Confira a data de nascimento.'; end if;

  select id into v_person from public.people where organization_id = p_org and user_id = auth.uid();
  if v_person is null then
    -- Mesma regra de grant_access: o cadastro com este e-mail e sem login é o da própria pessoa.
    select lower(email) into v_email from auth.users where id = auth.uid();
    select id into v_person from public.people
      where organization_id = p_org and user_id is null and email = v_email order by created_at limit 1;
  end if;
  if v_person is null then
    insert into public.people (organization_id, user_id, full_name, phone, email, birth_date, consent_on, created_by)
    values (p_org, auth.uid(), v_name, v_phone, v_email, p_birth, v_today, auth.uid());
  else
    update public.people set user_id = auth.uid(), full_name = v_name, phone = v_phone, birth_date = p_birth where id = v_person;
  end if;
  -- O financeiro mostra o nome do perfil.
  update public.profiles set full_name = v_name where id = auth.uid();
end $$;

revoke execute on function public.my_person(uuid), public.save_my_data(uuid, text, text, date) from public, anon;
grant execute on function public.my_person(uuid), public.save_my_data(uuid, text, text, date) to authenticated;
