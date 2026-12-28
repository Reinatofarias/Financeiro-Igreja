-- Pedidos de oração e lembretes: cada líder só lê os pedidos da sua arca e recebe só os avisos dela.
begin;
grant usage on schema tests to service_role;
grant execute on all functions in schema tests to service_role;
do $$
declare v_org uuid; k1 uuid; k2 uuid; p1 uuid; p2 uuid; r1 uuid; d date; w integer; n integer;
  key text := repeat('A', 87); r record;
begin
  perform tests.new_user(e) from unnest(array['pastor@o.test','lider1@o.test','lider2@o.test']) e;
  perform tests.login('pastor@o.test');
  v_org := public.create_organization('Oração Teste');
  d := app.org_today(v_org); w := extract(dow from d);
  select id into k1 from public.arks where organization_id = v_org order by sort limit 1;
  select id into k2 from public.arks where organization_id = v_org order by sort offset 1 limit 1;
  perform public.grant_access(v_org, tests.user_id('lider1@o.test'), 'Lia Um', null, 'lider_arca', null, k1);
  perform public.grant_access(v_org, tests.user_id('lider2@o.test'), 'Leo Dois', null, 'lider_arca', null, k2);
  p1 := public.save_person(v_org, null, 'Vera Visita', null, null, null, 'visitante', null, null, true, true, null, k1);
  p2 := public.save_person(v_org, null, 'Caio Outra', null, null, null, 'membro', null, null, true, true, null, k2);

  -- pedidos de oração
  perform tests.login('lider1@o.test');
  r1 := public.add_prayer_request(k1, p1, '  Saúde da mãe  ');
  perform public.add_prayer_request(k1, null, 'Pela arca');
  perform tests.eq((select request from public.prayer_requests where id = r1), 'Saúde da mãe', 'pedido gravado');
  perform tests.throws(format('select public.add_prayer_request(%L,null,%L)', k2, 'Teste'), 'não cuida', 'não pede em outra arca');
  perform tests.throws(format('select public.add_prayer_request(%L,%L,%L)', k1, p2, 'Teste'), 'não está na arca', 'pessoa de outra arca');
  perform tests.throws(format('select public.add_prayer_request(%L,null,%L)', k1, ' '), 'Escreva', 'pedido vazio');
  perform public.update_prayer_request(r1, 'orei');
  perform public.update_prayer_request(r1, 'respondido');
  perform tests.eq((select last_prayed_at is not null and answered_at is not null from public.prayer_requests where id = r1), true, 'orou e foi respondido');
  perform public.update_prayer_request(r1, 'reabrir');
  perform tests.eq((select answered_at is null from public.prayer_requests where id = r1), true, 'reabre');
  perform tests.throws('update public.prayer_requests set request = ''x''', 'denied', 'pedido só muda pela função');
  perform public.save_push_device('https://fcm.googleapis.com/fcm/send/um', key, repeat('b', 22));
  perform tests.throws(format('select public.save_push_device(%L,%L,%L)', 'https://10.0.0.1/x', key, repeat('b', 22)), 'check', 'endereço fora dos serviços de aviso');
  perform tests.throws(format('select public.save_push_device(%L,%L,%L)', 'https://fcm.googleapis.com.mau.test/x', key, repeat('b', 22)), 'check', 'endereço parecido não passa');
  perform tests.throws('select * from public.push_devices', 'denied', 'aparelhos não são lidos pelo aplicativo');
  perform tests.throws('select * from public.push_keys', 'denied', 'chave não é lida pelo aplicativo');
  perform tests.throws('select * from public.push_key_pair()', 'denied', 'chave só no servidor');
  perform tests.throws('select * from public.claim_ark_reminders()', 'denied', 'lembretes só no servidor');

  perform tests.login('lider2@o.test');
  perform tests.eq((select count(*) from public.prayer_requests), 0::bigint, 'outro líder não lê os pedidos');
  perform tests.throws(format('select public.update_prayer_request(%L,%L)', r1, 'orei'), 'não cuida', 'nem mexe neles');
  delete from public.prayer_requests where id = r1;
  perform public.save_push_device('https://web.push.apple.com/dois', key, repeat('b', 22));
  perform tests.login('pastor@o.test');
  perform tests.eq((select count(*) from public.prayer_requests), 2::bigint, 'administrador lê e o outro líder não apagou');
  perform tests.eq((select bool_or(new_data ? 'request' or new_data ? 'person_id') from public.audit_log where table_name = 'prayer_requests'), false, 'auditoria sem o pedido');

  -- lembretes: a arca 1 se reúne hoje à noite; a arca 2 se reuniu ontem e ninguém registrou
  reset role;
  update public.arks set weekday = null where organization_id = v_org;
  update public.arks set weekday = w, starts_at = '19:30' where id = k1;
  update public.arks set weekday = (w + 6) % 7, starts_at = '19:30' where id = k2;
  set local role service_role;
  select count(*) into n from public.push_key_pair('pub', 'priv');
  perform tests.eq((select public_key from public.push_key_pair('outra', 'outra')), 'pub', 'a chave não troca depois de criada');
  create temp table saida on commit drop as select * from public.claim_ark_reminders();
  perform tests.eq((select count(*) from saida), 2::bigint, 'um aviso para cada líder');
  select * into r from saida where kind = 'antes';
  perform tests.eq(r.visitors || ':' || r.prayers || ':' || r.tomorrow || ':' || r.endpoint, '1:2:false:https://fcm.googleapis.com/fcm/send/um', 'antes: visitantes e pedidos da própria arca');
  perform tests.eq((select registered from saida where kind = 'depois'), false, 'depois: falta registrar o encontro');
  perform tests.eq((select count(*) from public.claim_ark_reminders()), 0::bigint, 'não repete no mesmo dia');

  -- encontro de manhã avisa na véspera; encontro registrado sem visitante não gera aviso
  reset role;
  delete from public.ark_reminders;
  update public.arks set weekday = (w + 1) % 7, starts_at = '09:00' where id = k1;
  insert into public.ark_meetings (organization_id, ark_id, on_date) values (v_org, k2, d - 1);
  set local role service_role;
  perform tests.eq((select string_agg(kind || ':' || tomorrow, ',') from public.claim_ark_reminders()), 'antes:true', 'véspera e silêncio quando não há o que fazer');
  reset role;
  delete from public.ark_reminders;
  update public.arks set weekday = w, starts_at = null where id = k1;
  update public.access_grants set revoked_at = now() where ark_id = k1;
  set local role service_role;
  perform tests.eq((select count(*) from public.claim_ark_reminders()), 0::bigint, 'quem deixou de ser líder não recebe');
  reset role;
  delete from public.people where id = p1;
  perform tests.eq((select count(*) from public.prayer_requests where ark_id = k1), 1::bigint, 'apagar a pessoa leva os pedidos dela');
end $$;
rollback;
