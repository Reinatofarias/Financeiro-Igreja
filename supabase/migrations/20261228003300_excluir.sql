-- Excluir: o que foi cadastrado por engano sai do sistema.
-- Arca e setor só saem depois de desativados. No financeiro, só sai o cadastro que nunca foi usado:
-- lançamentos continuam sendo estornados, nunca apagados.
create function public.delete_item(p_type text, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_active boolean; v_table text; v_roles public.member_role[] := app.roles_manage();
begin
  if p_type = 'arca' then select organization_id, is_active into v_org, v_active from public.arks where id = p_id for update;
  elsif p_type = 'setor' then select organization_id, is_active into v_org, v_active from public.sectors where id = p_id for update;
  elsif p_type = 'visitante' then select organization_id into v_org from public.visitor_journeys where id = p_id for update;
  elsif p_type = 'encaminhamento' then select organization_id into v_org from public.sector_referrals where id = p_id for update;
  elsif p_type = 'entrada_kids' then select organization_id into v_org from public.kid_checkins where id = p_id for update;
  else
    v_table := case when p_type in ('categories', 'ministries', 'projects', 'funds', 'cost_centers', 'payment_methods', 'contacts', 'donors', 'financial_accounts') then p_type end;
    if v_table is null then raise exception 'Cadastro inválido.'; end if;
    execute format('select organization_id from public.%I where id = $1 for update', v_table) into v_org using p_id;
  end if;

  -- Quem não pode ver o cadastro recebe a mesma resposta de quem procura um que não existe.
  if v_org is null or not coalesce(app.in_church(v_org) or app.is_member(v_org), false) then raise exception 'Cadastro não encontrado.'; end if;

  if p_type in ('arca', 'setor') then
    perform app.require(v_org, array['admin']::public.member_role[]);
    if v_active then raise exception 'Desative antes de excluir.'; end if;
    delete from public.access_grants where organization_id = v_org and p_id = case p_type when 'arca' then ark_id else sector_id end;
    if p_type = 'arca' then
      update public.visitor_journeys set ark_id = null where organization_id = v_org and ark_id = p_id;
      delete from public.arks where id = p_id;
    else
      update public.events set sector_id = null where organization_id = v_org and sector_id = p_id;
      delete from public.sectors where id = p_id;
    end if;
  elsif p_type = 'visitante' then
    if not app.manages_visitors(v_org) then raise exception 'Só quem organiza os visitantes pode excluir.' using errcode = '42501'; end if;
    delete from public.visitor_journeys where id = p_id;
  elsif p_type = 'encaminhamento' then
    if not coalesce(app.leads_sector((select sector_id from public.sector_referrals where id = p_id)), false) then
      raise exception 'Você não cuida deste setor.' using errcode = '42501';
    end if;
    delete from public.sector_referrals where id = p_id;
  elsif p_type = 'entrada_kids' then
    if not app.serves_kids(v_org) then raise exception 'Você não cuida do Kids.' using errcode = '42501'; end if;
    delete from public.kid_checkins where id = p_id;
  else
    if v_table = 'contacts' then v_roles := app.roles_operate(); end if;
    perform app.require(v_org, v_roles);
    begin
      if v_table = 'categories' then delete from public.ledger_accounts where category_id = p_id;
      elsif v_table = 'financial_accounts' then delete from public.ledger_accounts where financial_account_id = p_id; end if;
      execute format('delete from public.%I where id = $1', v_table) using p_id;
    exception when foreign_key_violation then
      raise exception 'Este cadastro já foi usado e faz parte do histórico. Desative em vez de excluir.';
    end;
  end if;
end $$;

revoke execute on function public.delete_item(text, uuid) from public, anon;
grant execute on function public.delete_item(text, uuid) to authenticated;
