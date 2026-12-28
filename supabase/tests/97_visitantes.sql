-- Jornada do visitante: cadastro sem login, trilha com prazo e cada um vendo só os visitantes de que cuida.
begin;
grant usage on schema tests to service_role;
grant execute on all functions in schema tests to service_role;
do $$
declare v_org uuid; k1 uuid; k2 uuid; sc uuid; sa uuid; p uuid; j uuid; j2 uuid; d date; key text := repeat('A', 87);
begin
  perform tests.new_user(e) from unnest(array['pastor@v.test','cons@v.test','lider1@v.test','lider2@v.test','louvor@v.test']) e;
  perform tests.login('pastor@v.test');
  v_org := public.create_organization('Visitantes Teste');
  d := app.org_today(v_org);
  select id into k1 from public.arks where organization_id = v_org order by sort limit 1;
  select id into k2 from public.arks where organization_id = v_org order by sort offset 1 limit 1;
  select id into sc from public.sectors where organization_id = v_org and slug = 'consolidacao';
  select id into sa from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('cons@v.test'), 'Cida Consolida', null, 'lider_setor', sc, null);
  perform public.grant_access(v_org, tests.user_id('louvor@v.test'), 'Lu Louvor', null, 'lider_setor', sa, null);
  perform public.grant_access(v_org, tests.user_id('lider1@v.test'), 'Lia Um', null, 'lider_arca', null, k1);
  perform public.grant_access(v_org, tests.user_id('lider2@v.test'), 'Leo Dois', null, 'lider_arca', null, k2);
  perform tests.throws('select public.register_visitor(''Ana'',''81999990000'',null,null,false,null,true)', 'denied', 'cadastro público só pelo servidor');

  -- cadastro pelo QR code
  set local role service_role;
  perform tests.eq(public.register_visitor(' Ana   Visita ', '(81) 99999-0000', 'Macaxeira', 'convite', true, 'Pela família', true), true, 'cadastra');
  perform tests.eq(public.register_visitor('ANA V.', '81999990000', null, null, false, 'troca', true), false, 'mesma pessoa não duplica');
  perform tests.eq(public.register_visitor('Beto Visita', '81999990000', null, null, false, null, true), true, 'outra pessoa da família, mesmo telefone');
  perform tests.throws('select public.register_visitor(''Ana'',''81999990001'',null,null,false,null,false)', 'autoriza', 'exige autorização');
  perform tests.throws('select public.register_visitor(''Ana'',''999'',null,null,false,null,true)', 'WhatsApp', 'exige telefone');
  reset role;
  perform tests.login('cons@v.test');
  select id, person_id into j, p from public.visitor_journeys where prayer = 'Pela família';
  perform tests.eq((select source || ':' || step || ':' || wants_ark || ':' || (due_on - d) from public.visitor_journeys where id = j), 'qr:boas_vindas:true:1', 'jornada aberta, com prazo');
  perform tests.eq((select full_name || ':' || kind from public.people where id = p), 'Ana Visita:visitante', 'Consolidação vê a pessoa');
  perform tests.eq((select count(*) from public.visitor_journeys), 2::bigint, 'e todos os visitantes');
  perform tests.throws('update public.visitor_journeys set step = ''arca''', 'denied', 'passo só muda pela função');

  -- quem não cuida não vê
  perform tests.login('lider1@v.test');
  perform tests.eq((select count(*) from public.visitor_journeys), 0::bigint, 'líder de arca não vê os outros');
  perform tests.throws(format('select public.move_journey(%L,%L)', j, 'conversa'), 'não cuida', 'nem mexe');
  perform tests.throws(format('select public.assign_journey(%L,%L)', j, tests.user_id('lider1@v.test')), 'escolhem', 'nem se escala');
  perform tests.login('louvor@v.test');
  perform tests.eq((select count(*) from public.visitor_journeys) + (select count(*) from public.people where id = p), 0::bigint, 'outro setor não vê');

  -- responsável
  perform tests.login('cons@v.test');
  perform tests.eq((select count(*) from public.journey_owners(v_org)), 5::bigint, 'quem pode cuidar');
  perform tests.throws(format('select public.assign_journey(%L,%L)', j, gen_random_uuid()), 'acesso ao sistema', 'responsável precisa de acesso');
  perform public.assign_journey(j, tests.user_id('lider1@v.test'));
  perform tests.login('lider1@v.test');
  perform tests.eq((select full_name from public.people where id = p), 'Ana Visita', 'responsável vê a pessoa');
  perform tests.throws(format('select public.move_journey(%L)', j), 'anotação', 'anotação vazia');
  perform public.move_journey(j, 'conversa', 'Respondeu bem');
  perform tests.eq((select due_on - d from public.visitor_journeys where id = j), 7, 'novo prazo');
  perform public.add_to_group(p, null, k1);
  perform tests.eq((select ark_id from public.visitor_journeys where id = j), k1, 'entrar na arca fica na jornada');
  perform public.move_journey(j, null, 'Vem no sábado');
  perform tests.eq((select count(*) from public.visitor_events where journey_id = j), 3::bigint, 'histórico');
  perform public.move_journey(j, 'integrado');
  perform tests.eq((select kind from public.people where id = p), 'congregado', 'quem ficou deixa de ser visitante');
  perform tests.eq((select count(*) from public.visitor_journeys), 0::bigint, 'jornada encerrada sai da lista do responsável');
  perform tests.login('cons@v.test');
  perform tests.eq((select entered || ':' || joined || ':' || ended from public.visitor_summary(v_org, d - 1)), '2:1:0', 'resumo');
  perform public.move_journey(j, 'arca');
  perform tests.eq((select j2.closed_at is null and pe.kind = 'visitante' from public.visitor_journeys j2 join public.people pe on pe.id = j2.person_id where j2.id = j), true, 'reabre');

  -- visitante cadastrado na arca entra na trilha com o líder
  perform tests.login('lider2@v.test');
  perform public.save_ark_meeting(k2, null, d, null, null, 0, '{}', '[{"name":"Caio Novo","phone":"81988887777"}]', true);
  select id into j2 from public.visitor_journeys;
  perform tests.eq((select source || ':' || (owner_id = auth.uid()) || ':' || (ark_id = k2) from public.visitor_journeys where id = j2), 'arca:true:true', 'visitante da arca fica com o líder');
  perform tests.login('pastor@v.test');
  perform public.save_person(v_org, (select person_id from public.visitor_journeys where id = j2), 'Caio Novo', '81988887777', null, null, 'membro', null, null, true, true);
  perform tests.eq((select step from public.visitor_journeys where id = j2), 'integrado', 'virou membro no cadastro, terminou a trilha');
  perform tests.eq((select bool_or(new_data ? 'prayer' or new_data ? 'person_id') from public.audit_log where table_name = 'visitor_journeys'), false, 'auditoria sem dados da pessoa');

  -- lembretes: Ana é de lider1 e venceu; Beto está sem ninguém e venceu
  perform public.save_push_device('https://fcm.googleapis.com/fcm/send/pastor', key, repeat('b', 22));
  perform tests.login('lider1@v.test');
  perform public.save_push_device('https://fcm.googleapis.com/fcm/send/um', key, repeat('b', 22));
  perform tests.throws('select * from public.claim_visitor_reminders()', 'denied', 'lembretes só no servidor');
  reset role;
  update public.visitor_journeys set due_on = d where closed_at is null;
  set local role service_role;
  perform tests.eq((select string_agg(split_part(endpoint, '/', 6) || ':' || mine || ':' || unassigned, ',' order by endpoint) from public.claim_visitor_reminders()), 'pastor:0:1,um:1:0', 'cada um recebe o seu');
  perform tests.eq((select count(*) from public.claim_visitor_reminders()), 0::bigint, 'uma vez por dia');
  perform tests.eq((select count(*) from public.visitor_manager_devices()), 1::bigint, 'novo cadastro avisa quem organiza');
  reset role;
  update public.access_grants set revoked_at = now() where user_id = tests.user_id('lider1@v.test');
  perform tests.login('lider1@v.test');
  perform tests.eq((select count(*) from public.visitor_journeys), 0::bigint, 'sem acesso, não vê mais');
  reset role;
  delete from public.people where id = p;
  perform tests.eq((select count(*) from public.visitor_events where journey_id = j), 0::bigint, 'apagar a pessoa apaga a jornada');
end $$;
rollback;
