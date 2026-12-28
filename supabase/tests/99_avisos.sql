-- Avisos: cada pessoa recebe só o que é dela, nada se repete e a igreja pode desligar cada tipo.
begin;
do $$
declare v_org uuid; s uuid; k uuid; ana uuid; f1 uuid; r uuid; e uuid; c uuid; d date; key text := repeat('a', 87); u text;
begin
  perform tests.new_user(x) from unnest(array['pastor@nt.test','lia@nt.test','tito@nt.test','sup@nt.test']) x;
  perform tests.login('pastor@nt.test');
  v_org := public.create_organization('Notícias Teste');
  d := app.org_today(v_org);
  select id into s from public.sectors where organization_id = v_org and slug = 'adorai';
  select id into k from public.arks where organization_id = v_org order by sort limit 1;
  select id into f1 from public.duty_roles where sector_id = s and name = 'Vocal';
  perform public.grant_access(v_org, tests.user_id('lia@nt.test'), 'Lia Louvor', null, 'lider_setor', s, null);
  perform public.grant_access(v_org, tests.user_id('tito@nt.test'), 'Tito Arca', null, 'lider_arca', null, k);
  perform public.grant_access(v_org, tests.user_id('sup@nt.test'), 'Sônia Sup', null, 'supervisor_arcas', null, null);
  ana := public.save_person(v_org, null, 'Ana Souza', null, null, null, 'membro', null, null, true, true, s, null);
  r := public.create_roster(s, 'Culto', d + 2, '18:00', null);
  perform public.assign_roster(r, f1, ana);
  select id into c from public.categories where organization_id = v_org and kind = 'despesa' and parent_id is not null limit 1;
  perform public.create_bill(v_org, 'pagar', 'Energia', 25000, d + 1, c);
  foreach u in array array['pastor', 'lia', 'tito', 'sup'] loop
    perform tests.login(u || '@nt.test');
    perform public.save_push_device('https://fcm.googleapis.com/fcm/send/' || u, key, repeat('b', 22));
  end loop;
  perform tests.throws(format('select public.set_notice(%L, %L, false)', v_org, 'contas_vencer'), 'permissão', 'só administrador escolhe os avisos');
  perform tests.throws('select * from public.claim_daily_notices()', 'denied', 'avisos só no servidor');
  perform tests.throws('select * from public.daily_notices', 'denied', 'o que já saiu não é lido');
  perform tests.throws(format('insert into public.notices_off values (%L, %L)', v_org, 'contas_vencer'), 'denied', 'a escolha passa pela função');
  reset role;
  insert into public.events (organization_id, slug, title, starts_at, status, sector_id) values
    (v_org, 'conf', 'Conferência', ((d + 1)::timestamp + interval '19 hours') at time zone (select timezone from public.organizations where id = v_org), 'publicado', s) returning id into e;
  insert into public.event_registrations (organization_id, event_id, full_name, phone, people) values (v_org, e, 'Eva', '81999990001', 3);

  create temp table saida on commit drop as select split_part(n.endpoint, '/', 6) as quem, n.* from public.claim_daily_notices() n;
  perform tests.eq((select string_agg(quem || ':' || total, ',' order by quem) from saida where kind = 'escala_pendente'), 'lia:1', 'só o líder do setor sabe quem falta responder');
  perform tests.eq((select string_agg(quem || ':' || total, ',' order by quem) from saida where kind = 'evento_vespera'), 'lia:3', 'o setor que recebe o evento');
  perform tests.eq((select string_agg(quem || ':' || total, ',' order by quem) from saida where kind = 'contas_vencer'), 'pastor:1', 'conta a vencer só para o financeiro');
  perform tests.eq((select string_agg(quem || ':' || total || '/' || extra, ',' order by quem) from saida where kind = 'arcas_semana'),
    case when extract(dow from d) = 1 then 'pastor:1/1,sup:1/1' end, 'resumo das arcas só na segunda-feira');
  perform tests.eq((select count(*) from public.claim_daily_notices()), 0::bigint, 'não repete no mesmo dia');

  -- desligar vale para o aviso da manhã e para o da hora
  delete from public.daily_notices;
  perform tests.eq((select count(*) from public.sector_notice_devices(s, 'encaminhamento')), 1::bigint, 'encaminhamento ligado');
  perform tests.login('pastor@nt.test');
  perform public.set_notice(v_org, x, false) from unnest(array['contas_vencer', 'encaminhamento', 'visitante_novo', 'visitante_responsavel']) x;
  perform public.set_notice(v_org, 'contas_vencer', false);
  perform tests.throws(format('select public.set_notice(%L, %L, false)', v_org, 'inventado'), 'check', 'aviso que não existe');
  reset role;
  perform tests.eq((select count(*) from public.claim_daily_notices() n where n.kind = 'contas_vencer'), 0::bigint, 'desligado não sai');
  perform tests.eq((select count(*) from public.sector_notice_devices(s, 'encaminhamento')), 0::bigint, 'desligado na hora também');
  perform tests.eq((select count(*) from public.visitor_manager_devices() v where v.endpoint like '%/pastor'), 0::bigint, 'visitante novo desligado');

  -- quem recebe um visitante para cuidar
  perform tests.login('pastor@nt.test');
  perform public.set_notice(v_org, 'visitante_responsavel', true);
  perform public.set_notice(v_org, 'contas_vencer', true);
  perform public.save_person(v_org, null, 'Vera Visita', null, null, null, 'visitante', null, null, true, true, null, null);
  select id into r from public.visitor_journeys where organization_id = v_org;
  perform public.assign_journey(r, tests.user_id('tito@nt.test'));
  reset role;
  perform tests.eq((select string_agg(split_part(endpoint, '/', 6), ',') from public.journey_owner_devices(r)), 'tito', 'avisa quem vai cuidar');
  perform tests.eq((select count(*) from public.claim_daily_notices() n where n.kind = 'contas_vencer'), 1::bigint, 'religado volta a sair');
  update public.access_grants set revoked_at = now() where user_id = tests.user_id('lia@nt.test');
  delete from public.daily_notices;
  perform tests.eq((select count(*) from public.claim_daily_notices() n where n.endpoint like '%/lia'), 0::bigint, 'quem deixou de liderar não recebe');
end $$;
rollback;
