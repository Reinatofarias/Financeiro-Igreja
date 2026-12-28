-- Minha conta: a pessoa corrige só os próprios dados, sem mudar a situação nem os acessos.
begin;
do $$
declare v_org uuid; s uuid; ana uuid; r record;
begin
  perform tests.new_user(x) from unnest(array['pastor@md.test','lia@md.test','fora@md.test']) x;
  perform tests.login('pastor@md.test');
  v_org := public.create_organization('Meus Dados Teste');
  select id into s from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('lia@md.test'), 'Lia Louvor', '81999990001', 'lider_setor', s, null);
  ana := public.save_person(v_org, null, 'Ana Souza', '81999990002', null, null, 'membro', null, null, true, true, s, null);

  -- Quem administra ainda não tinha cadastro: salvar cria um só, mesmo repetindo.
  perform public.save_my_data(v_org, 'Pastor Teste', '(81) 98888-0001', '1970-05-10');
  perform public.save_my_data(v_org, 'Pastor Teste Silva', '(81) 98888-0001', '1970-05-10');
  perform tests.eq((select count(*) from public.people where user_id = tests.user_id('pastor@md.test')), 1::bigint, 'um cadastro por login');

  perform tests.login('lia@md.test');
  select * into r from public.my_person(v_org);
  perform tests.eq(r.phone, '81999990001', 'a pessoa vê o próprio telefone');
  perform public.save_my_data(v_org, ' Lia Moraes ', '(81) 97777-0001', '1990-02-03');
  select * into r from public.my_person(v_org);
  perform tests.eq(r.full_name, 'Lia Moraes', 'nome corrigido');
  perform tests.eq(r.phone, '81977770001', 'telefone corrigido');
  perform tests.eq(r.kind, 'membro', 'situação não muda');
  perform tests.eq((select full_name from public.profiles where id = tests.user_id('lia@md.test')), 'Lia Moraes', 'nome igual no financeiro');
  perform tests.eq((select full_name from public.people where id = ana), 'Ana Souza', 'os dados de outra pessoa não mudam');
  perform tests.throws(format('select public.save_my_data(%L,%L,%L,null)', v_org, 'Lia Moraes', '123'), 'DDD', 'telefone sem DDD');
  perform tests.throws(format('select public.save_my_data(%L,%L,null,%L)', v_org, 'Lia Moraes', '2990-01-01'), 'nascimento', 'nascimento no futuro');
  perform tests.throws(format('select public.save_my_data(%L,%L,null,null)', v_org, 'L'), 'nome', 'nome curto');

  perform tests.login('fora@md.test');
  perform tests.eq((select count(*) from public.my_person(v_org)), 0::bigint, 'quem não é da igreja não lê');
  perform tests.throws(format('select public.save_my_data(%L,%L,null,null)', v_org, 'Gente de Fora'), 'permiss', 'quem não é da igreja não grava');
  set local role anon;
  perform tests.throws(format('select * from public.my_person(%L)', v_org), 'denied', 'sem login não lê');
  reset role;
end $$;
rollback;
