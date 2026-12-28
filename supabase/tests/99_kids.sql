-- Kids: só a equipe vê, o código libera a saída e irmãos dividem o código.
begin;
do $$
declare v_org uuid; sk uuid; sl uuid; a uuid; b uuid; o uuid; ca text; cb text; co text; ia uuid; ib uuid; io uuid; d date; wrong text;
begin
  perform tests.new_user(x) from unnest(array['pastor@k.test','kids@k.test','louvor@k.test']) x;
  perform tests.login('pastor@k.test');
  v_org := public.create_organization('Kids Teste');
  d := app.org_today(v_org);
  select id into sk from public.sectors where organization_id = v_org and slug = 'kids';
  select id into sl from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('kids@k.test'), 'Kelly Kids', null, 'lider_setor', sk, null);
  perform public.grant_access(v_org, tests.user_id('louvor@k.test'), 'Lu Louvor', null, 'lider_setor', sl, null);

  perform tests.login('kids@k.test');
  a := public.save_kid(null, v_org, ' Ana  Lima ', d - 1500, 'Alergia a leite', 'Marta Lima', '(81) 99999-0000', 'Avó Rosa', false, true);
  b := public.save_kid(null, v_org, 'Beto Lima', d - 2500, null, 'Marta Lima', '81999990000', null, true, true);
  o := public.save_kid(null, v_org, 'Ana Souza', d - 1500, null, 'Caio Souza', '81999990001', null, false, true);
  perform tests.throws(format('select public.save_kid(null,%L,%L,%L,null,%L,%L,null,false,true)', v_org, 'ANA L', d - 1500, 'Marta', '81999990000'), 'já está cadastrada', 'não duplica');
  perform tests.throws(format('select public.save_kid(null,%L,%L,%L,null,%L,%L,null,false,false)', v_org, 'Davi', d - 1500, 'Marta', '81999990000'), 'autorizou', 'exige autorização');
  perform tests.throws(format('select public.save_kid(null,%L,%L,%L,null,%L,%L,null,false,true)', v_org, 'Davi', d - 9000, 'Marta', '81999990000'), 'nascimento', 'adulto não entra');

  ca := public.kid_check_in(a); cb := public.kid_check_in(b); co := public.kid_check_in(o);
  perform tests.eq(ca, cb, 'irmãos dividem o código');
  perform tests.eq(ca <> co, true, 'outra família tem outro código');
  perform tests.throws(format('select public.kid_check_in(%L)', a), 'já entrou', 'não entra duas vezes');
  perform tests.throws('select code from public.kid_checkins', 'denied', 'ninguém lê o código');
  select id into ia from public.kid_checkins where kid_id = a;
  select id into ib from public.kid_checkins where kid_id = b;
  select id into io from public.kid_checkins where kid_id = o;
  perform tests.throws(format('select public.kid_check_out(%L,%L,null)', ia, co), 'não confere', 'código de outra família não libera');
  perform tests.throws(format('select public.kid_check_out(%L,%L,%L)', ia, co, 'Tia Joana levou'), 'não confere', 'nem com anotação');
  perform tests.throws(format('select public.kid_check_out(%L,null,null)', ia), 'quem está levando', 'sem código exige quem levou');
  perform tests.throws(format('select public.delete_kid(%L)', a), 'ainda está no Kids', 'não apaga quem está dentro');

  perform tests.login('louvor@k.test');
  perform tests.eq((select count(*) from public.kids) + (select count(id) from public.kid_checkins), 0::bigint, 'outro setor não vê');
  perform tests.throws(format('select public.kid_check_out(%L,%L,null)', ia, ca), 'não cuida', 'nem libera');
  perform tests.throws(format('select public.kid_check_in(%L)', a), 'não cuida', 'nem registra entrada');

  perform tests.login('kids@k.test');
  perform public.kid_check_out(ia, ' ' || ca || ' ', 'ignorada');
  perform tests.eq((select out_note from public.kid_checkins where id = ia), null::text, 'com código não guarda anotação');
  perform public.kid_check_out(ib, '', 'Avó Rosa, documento conferido');
  perform tests.throws(format('select public.kid_check_out(%L,%L,null)', ia, ca), 'já foi registrada', 'uma saída só');

  -- saída esquecida em outro dia
  reset role;
  update public.kid_checkins set on_date = d - 7 where id = io;
  perform tests.login('pastor@k.test');
  perform public.kid_check_in(o);
  perform tests.eq((select out_note from public.kid_checkins where id = io), 'Saída não registrada no dia', 'fecha a esquecida');
  perform public.save_kid(b, null, 'Beto Lima', d - 2500, 'Asma', 'Marta Lima', '81999990000', null, false, false);
  perform tests.eq((select care from public.kids where id = b), 'Asma', 'pastor edita');
  perform public.delete_kid(a);
  perform tests.eq((select count(id) from public.kid_checkins where kid_id = a), 0::bigint, 'apagou com o histórico');
  perform tests.eq((select count(*) from public.audit_log where table_name in ('kids', 'kid_checkins') and (coalesce(old_data::text, '') || coalesce(new_data::text, '')) ~ 'Lima|Asma|leite|8199|"code"|Rosa'), 0::bigint, 'auditoria sem dados da criança');
end $$;
rollback;
