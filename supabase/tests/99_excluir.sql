-- Excluir: cada um só apaga o que cuida, e o financeiro usado não se apaga.
begin;
grant usage on schema tests to service_role;
grant execute on all functions in schema tests to service_role;
do $$
declare v_org uuid; k uuid; sc uuid; sa uuid; ev uuid; pid uuid; j uuid; r uuid; kid uuid; e uuid; cat uuid; ct uuid; acc uuid; d date; n bigint;
begin
  perform tests.new_user(x) from unnest(array['p@x.test','cons@x.test','lou@x.test','fora@x.test']) x;
  perform tests.login('p@x.test');
  v_org := public.create_organization('Excluir Teste');
  d := app.org_today(v_org);
  select id into k from public.arks where organization_id = v_org order by sort limit 1;
  select id into sc from public.sectors where organization_id = v_org and slug = 'consolidacao';
  select id into sa from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('cons@x.test'), 'Cida', null, 'lider_setor', sc, null);
  perform public.grant_access(v_org, tests.user_id('lou@x.test'), 'Lu', null, 'lider_setor', sa, null);
  ev := public.save_event(null, v_org, 'Culto especial', null, null, d + 5, '19:00', null, null, sa, false, null);

  set local role service_role;
  perform public.register_visitor('Ana Visita', '81999990000', null, null, true, null, true);
  reset role;
  perform tests.login('p@x.test');
  select id, person_id into j, pid from public.visitor_journeys where organization_id = v_org;
  perform public.refer_person(sc, pid, 'oi');
  select id into r from public.sector_referrals where person_id = pid;
  kid := public.save_kid(null, v_org, 'Davi Souza', d - 1500, null, 'Caio Souza', '81999990001', null, false, true);
  e := (public.kid_enter(kid) ->> 'id')::uuid;

  perform tests.login('fora@x.test');
  perform tests.throws(format('select public.delete_item(%L,%L)', 'visitante', j), 'não encontrado', 'quem é de fora não apaga');
  perform tests.login('lou@x.test');
  perform tests.throws(format('select public.delete_item(%L,%L)', 'visitante', j), 'organiza os visitantes', 'outro setor não apaga visitante');
  perform tests.throws(format('select public.delete_item(%L,%L)', 'encaminhamento', r), 'não cuida', 'nem encaminhamento');
  perform tests.throws(format('select public.delete_item(%L,%L)', 'arca', k), 'permissão', 'nem arca');
  select id into cat from public.categories where organization_id = v_org limit 1;
  perform tests.login('p@x.test');
  select id into cat from public.categories where organization_id = v_org limit 1;
  perform tests.login('lou@x.test');
  perform tests.throws(format('select public.delete_item(%L,%L)', 'categories', cat), 'permissão', 'nem o financeiro');

  perform tests.login('cons@x.test');
  perform public.delete_item('encaminhamento', r);
  perform public.delete_item('visitante', j);
  perform tests.login('p@x.test');
  perform tests.eq((select count(*) from public.visitor_journeys) + (select count(*) from public.sector_referrals), 0::bigint, 'Consolidação apaga os dois');
  perform tests.eq((select count(*) from public.people where id = pid), 1::bigint, 'a pessoa continua no cadastro');

  perform public.delete_item('entrada_kids', e);
  perform tests.eq((select count(*) from public.kid_checkins) || ':' || (select count(*) from public.kids), '0:1', 'apaga só a entrada');

  perform tests.throws(format('select public.delete_item(%L,%L)', 'setor', sa), 'Desative', 'setor ativo não sai');
  perform public.revoke_access(g.id) from public.access_grants g where g.sector_id = sa and g.revoked_at is null;
  perform public.set_group_active(v_org, 'setor', sa, false);
  perform public.delete_item('setor', sa);
  perform tests.eq((select count(*) from public.sectors where id = sa), 0::bigint, 'setor desativado sai');
  perform tests.eq((select count(*) from public.events where id = ev and sector_id is null), 1::bigint, 'o evento fica, sem setor');
  perform public.set_group_active(v_org, 'arca', k, false);
  perform public.delete_item('arca', k);
  perform tests.eq((select count(*) from public.arks where id = k), 0::bigint, 'arca desativada sai');

  insert into public.contacts (organization_id, name, kind) values (v_org, 'Loja Teste', 'fornecedor') returning id into ct;
  perform public.delete_item('contacts', ct);
  insert into public.categories (organization_id, name, kind) values (v_org, 'Engano', 'despesa') returning id into cat;
  perform public.delete_item('categories', cat);
  perform tests.eq((select count(*) from public.categories where id = cat) + (select count(*) from public.contacts where id = ct), 0::bigint, 'cadastro sem uso sai');
  insert into public.categories (organization_id, name, kind) values (v_org, 'Usada', 'despesa') returning id into cat;
  insert into public.categories (organization_id, name, kind, parent_id) values (v_org, 'Dentro', 'despesa', cat);
  perform tests.throws(format('select public.delete_item(%L,%L)', 'categories', cat), 'já foi usado', 'cadastro em uso não sai');
  perform tests.eq((select count(*) from public.ledger_accounts where category_id = cat), 1::bigint, 'e nada fica pela metade');
  insert into public.financial_accounts (organization_id, name, kind, opening_date) values (v_org, 'Conta engano', 'banco', d) returning id into acc;
  perform public.delete_item('financial_accounts', acc);
  perform tests.eq((select count(*) from public.financial_accounts where id = acc), 0::bigint, 'conta sem movimento sai');
  perform tests.throws(format('select public.delete_item(%L,%L)', 'organizations', v_org), 'inválido', 'só o que está na lista');
end $$;
rollback;
