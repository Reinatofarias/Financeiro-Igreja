-- Avisos das escalas: a pessoa ativa pelo link, recebe só o que é dela e nada se repete.
begin;
do $$
declare v_org uuid; s uuid; ana uuid; beto uuid; f1 uuid; f2 uuid; amanha uuid; tres uuid; longe uuid; t uuid; tb uuid; ta uuid; d date; key text := repeat('a', 87); n bigint;
begin
  perform tests.new_user(x) from unnest(array['pastor@av.test','lia@av.test']) x;
  perform tests.login('pastor@av.test');
  v_org := public.create_organization('Avisos Teste');
  d := app.org_today(v_org);
  select id into s from public.sectors where organization_id = v_org and slug = 'adorai';
  select id into f1 from public.duty_roles where sector_id = s and name = 'Vocal';
  select id into f2 from public.duty_roles where sector_id = s and name = 'Teclado';
  perform public.grant_access(v_org, tests.user_id('lia@av.test'), 'Lia Louvor', null, 'lider_setor', s, null);
  ana := public.save_person(v_org, null, 'Ana Souza', null, null, null, 'membro', null, null, true, true, s, null);
  beto := public.save_person(v_org, null, 'Beto Lima', null, null, null, 'membro', null, null, true, true, s, null);
  perform tests.login('lia@av.test');
  perform public.save_push_device('https://fcm.googleapis.com/fcm/send/lia', key, repeat('b', 22));
  perform tests.eq(public.has_push_device('https://fcm.googleapis.com/fcm/send/lia'), true, 'minha conta sabe o que está ligado');
  perform tests.eq(public.has_push_device('https://fcm.googleapis.com/fcm/send/ana'), false, 'aparelho não ligado');
  amanha := public.create_roster(s, 'Culto', d + 1, '18:00', null);
  tres := public.create_roster(s, 'Ensaio', d + 3, '19:30', null);
  longe := public.create_roster(s, 'Conferência', d + 9, '19:30', null);
  perform public.assign_roster(amanha, f1, ana); perform public.assign_roster(amanha, f2, ana); perform public.assign_roster(amanha, f1, beto);
  perform public.assign_roster(tres, f1, ana); perform public.assign_roster(tres, f1, beto); perform public.assign_roster(longe, f1, ana);
  select token into t from public.roster_people where roster_id = longe and person_id = ana;
  select token into tb from public.roster_people where roster_id = tres and person_id = beto;
  select token into ta from public.roster_people where roster_id = amanha and person_id = beto;

  set local role anon;
  perform public.save_roster_device(t, 'https://fcm.googleapis.com/fcm/send/ana', key, repeat('b', 22));
  perform public.save_roster_device(tb, 'https://fcm.googleapis.com/fcm/send/beto', key, repeat('b', 22));
  perform tests.eq(public.has_roster_device(t, 'https://fcm.googleapis.com/fcm/send/ana'), true, 'ligado');
  perform tests.eq(public.has_roster_device(t, 'https://fcm.googleapis.com/fcm/send/beto'), false, 'não vê o aparelho de outra pessoa');
  perform tests.throws(format('select public.save_roster_device(%L,%L,%L,%L)', t, 'https://10.0.0.1/x', key, repeat('b', 22)), 'check', 'endereço fora dos serviços de aviso');
  perform tests.throws(format('select public.save_roster_device(%L,%L,%L,%L)', gen_random_uuid(), 'https://fcm.googleapis.com/x', key, repeat('b', 22)), 'não está mais aberta', 'link inventado');
  perform tests.throws('select * from public.roster_devices', 'denied', 'aparelhos não são lidos');
  perform tests.throws('select * from public.claim_roster_reminders()', 'denied', 'avisos só no servidor');
  perform tests.throws(format('select * from public.roster_leader_devices(%L)', t), 'denied', 'celulares do líder só no servidor');
  perform public.answer_roster(ta, false, null);
  perform public.answer_roster(tb, true, null);
  reset role;

  perform tests.eq((select string_agg(endpoint, ',') from public.roster_leader_devices(ta)), 'https://fcm.googleapis.com/fcm/send/lia', 'quem não pode avisa o líder');
  perform tests.eq((select count(*) from public.roster_leader_devices(tb)), 0::bigint, 'quem confirma não avisa o líder');
  create temp table saida on commit drop as select * from public.claim_roster_reminders();
  perform tests.eq((select string_agg(split_part(endpoint, '/', 6) || ':' || kind || ':' || roles || ':' || pending, ' | ' order by kind) from saida),
    'ana:responder:Vocal:true | ana:vespera:Vocal, Teclado:true', 'véspera junta as funções, e três dias antes só quem não respondeu');
  perform tests.eq((select count(*) from public.claim_roster_reminders()), 0::bigint, 'não repete');
  reset role;

  perform tests.login('lia@av.test');
  update public.rosters set on_date = d + 1 where id = tres;
  reset role;
  perform tests.eq((select count(*) from public.claim_roster_reminders()), 2::bigint, 'mudou o dia: avisa de novo');
  perform public.drop_push_device('https://fcm.googleapis.com/fcm/send/ana');
  reset role;
  set local role anon;
  perform tests.eq(public.has_roster_device(t, 'https://fcm.googleapis.com/fcm/send/ana'), false, 'aparelho que sumiu é esquecido');
  perform public.remove_roster_device(tb, 'https://fcm.googleapis.com/fcm/send/beto');
  perform tests.eq(public.has_roster_device(tb, 'https://fcm.googleapis.com/fcm/send/beto'), false, 'desativa pelo link');
  reset role;
end $$;
rollback;
