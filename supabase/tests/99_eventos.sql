-- Eventos: quem organiza, quem recebe na porta, inscrição sem login, vagas e a primeira visita virando jornada.
begin;
grant usage on schema tests to service_role;
grant execute on all functions in schema tests to service_role;
do $$
declare v_org uuid; sd uuid; sl uuid; e uuid; e2 uuid; t uuid; t2 uuid; r uuid; r2 uuid; d date; j jsonb;
begin
  perform tests.new_user(x) from unnest(array['pastor@e.test','past2@e.test','diac@e.test','louvor@e.test']) x;
  perform tests.login('pastor@e.test');
  v_org := public.create_organization('Eventos Teste');
  d := app.org_today(v_org) + 10;
  select id into sd from public.sectors where organization_id = v_org and slug = 'diaconato';
  select id into sl from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('past2@e.test'), 'Paulo Pastor', null, 'pastor', null, null);
  perform public.grant_access(v_org, tests.user_id('diac@e.test'), 'Dora Diaconisa', null, 'lider_setor', sd, null);
  perform public.grant_access(v_org, tests.user_id('louvor@e.test'), 'Lu Louvor', null, 'lider_setor', sl, null);
  -- As funções do site usam a primeira igreja do banco; aqui, a deste teste.
  reset role;
  update public.organizations set created_at = '2000-01-01' where id = v_org;

  -- o pastor cria e publica
  perform tests.login('past2@e.test');
  e := public.save_event(null, v_org, ' Conferência  de Mulheres! ', 'Venha', 'Rua A', d, '19:00', null, '01:00', sd, true, 5);
  e2 := public.save_event(null, v_org, 'Conferência de Mulheres', null, null, d, '09:00', d + 2, '12:00', null, false, null);
  perform tests.eq((select string_agg(slug, ',' order by slug) from public.events), 'conferencia-de-mulheres,conferencia-de-mulheres-2', 'endereço sem repetir');
  perform tests.eq((select ends_at - starts_at from public.events where id = e), interval '6 hours', 'termina depois da meia-noite');
  perform tests.eq((select starts_at from public.events where id = e), (d + time '19:00') at time zone 'America/Recife', 'hora da igreja');
  perform tests.throws(format('select public.save_event(null,%L,%L,null,null,%L,%L,%L,%L,null,true,null)', v_org, 'Ruim', d, '19:00', d, '18:00'), 'terminar depois', 'fim antes do começo');
  perform tests.throws('update public.events set title = ''x''', 'denied', 'só pelas funções');
  set local role service_role;
  perform tests.eq(public.public_events(), '[]'::jsonb, 'rascunho não aparece');
  perform tests.eq(public.event_by_slug('conferencia-de-mulheres'), null::jsonb, 'nem pelo endereço');
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres'',''Ana Lima'',''81999990000'',1,false,true)', 'encerradas', 'nem aceita inscrição');
  reset role;
  perform tests.login('past2@e.test');
  perform public.set_event_status(e, 'publicado');
  perform public.set_event_status(e2, 'publicado');

  -- inscrição sem login
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres'',''Ana Lima'',''81999990000'',1,false,true)', 'denied', 'inscrição só pelo servidor');
  perform tests.throws('select public.event_ticket(gen_random_uuid())', 'denied', 'ingresso só pelo servidor');
  set local role service_role;
  perform tests.eq(jsonb_array_length(public.public_events()), 2, 'site mostra os publicados');
  t := public.register_for_event('conferencia-de-mulheres', ' Ana  Lima ', '(81) 99999-0000', 3, true, true);
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres'',''ANA L'',''81999990000'',1,false,true)', 'Já existe', 'mesma pessoa');
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres'',''Bia'',''81999990001'',3,false,true)', 'Restam só 2', 'vagas');
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres'',''Bia'',''81999990001'',1,false,false)', 'autoriza', 'autorização');
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres'',''Bia'',''81999990001'',11,false,true)', '10 pessoas', 'limite por inscrição');
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres-2'',''Bia'',''81999990001'',1,false,true)', 'encerradas', 'evento sem inscrição');
  t2 := public.register_for_event('conferencia-de-mulheres', 'Bia Souza', '81999990000', 2, false, true);
  perform tests.throws('select public.register_for_event(''conferencia-de-mulheres'',''Caio'',''81999990002'',1,false,true)', 'acabaram', 'lotado');
  j := public.event_ticket(t);
  perform tests.eq((j ->> 'name') || ':' || (j ->> 'people') || ':' || (j -> 'event' ->> 'left'), 'Ana Lima:3:0', 'ingresso');
  perform public.cancel_ticket(t2);
  perform tests.eq(public.event_ticket(t2), null::jsonb, 'desistiu: os dados saem');
  perform tests.eq((public.event_by_slug('conferencia-de-mulheres') ->> 'left')::integer, 2, 'e a vaga volta');
  t2 := public.register_for_event('conferencia-de-mulheres', 'Bia Souza', '81999990000', 1, false, true);
  reset role;
  select id into r from public.event_registrations where token = t;
  select id into r2 from public.event_registrations where token = t2;

  -- outro setor não vê; o setor responsável vê e recebe, mas não organiza
  perform tests.login('louvor@e.test');
  perform tests.eq((select count(*) from public.events) + (select count(*) from public.event_registrations) + (select count(*) from public.event_totals(v_org)), 0::bigint, 'outro setor não vê');
  perform tests.throws(format('select public.check_in_event(%L,true)', r), 'não cuida', 'nem recebe');
  perform tests.login('diac@e.test');
  perform tests.eq((select string_agg(id::text, ',') from public.events), e::text, 'vê só o evento do setor');
  perform tests.throws(format('select public.set_event_status(%L,%L)', e, 'cancelado'), 'administradores e pastores', 'não cancela');
  perform tests.throws(format('select public.remove_registration(%L)', r), 'administradores e pastores', 'não tira inscrição');
  perform tests.throws(format('select public.save_event(null,%L,%L,null,null,%L,%L,null,null,null,true,null)', v_org, 'Meu', d, '19:00'), 'administradores e pastores', 'não cria');
  perform public.check_in_event(r, true);
  perform public.check_in_event(r, true);
  perform public.check_in_event(r2, true);
  perform tests.eq((select people || ':' || arrived from public.event_totals(v_org)), '4:4', 'totais contam pessoas');
  perform public.check_in_event(r2, false);
  perform public.check_in_event(r, false);
  perform public.check_in_event(r, true);
  perform tests.eq((select arrived from public.event_totals(v_org)), 3, 'desmarcou');

  -- só quem disse que é a primeira vez, e chegou, vira visitante, uma vez só
  perform tests.login('past2@e.test');
  perform tests.eq((select string_agg(p.full_name || ':' || v.source || ':' || v.step, ',') from public.visitor_journeys v join public.people p on p.id = v.person_id), 'Ana Lima:evento:boas_vindas', 'jornada do visitante');

  -- cuidados ao mudar
  perform tests.throws(format('select public.save_event(%L,null,%L,null,null,%L,%L,null,null,null,true,3)', e, 'Conferência', d, '19:00'), '4 pessoas', 'vagas abaixo dos inscritos');
  perform tests.throws(format('select public.set_event_status(%L,%L)', e, 'rascunho'), 'inscritas', 'não some com inscritos');
  perform tests.throws(format('select public.delete_event(%L)', e), 'inscritas', 'não apaga com inscritos');
  perform public.save_event(e, null, 'Conferência', null, null, d, '20:00', null, null, sd, true, 10);
  perform tests.eq((select title || ':' || slug from public.events where id = e), 'Conferência:conferencia-de-mulheres', 'o endereço não muda');
  perform public.delete_event(e2);
  perform public.set_event_status(e, 'cancelado');
  set local role service_role;
  perform tests.eq(public.public_events(), '[]'::jsonb, 'cancelado sai do site');
  perform tests.eq((public.event_ticket(t) -> 'event' ->> 'cancelled')::boolean, true, 'e o ingresso avisa');
  perform tests.throws(format('select public.cancel_ticket(%L)', t), 'já foi registrada', 'chegou, não cancela');
  reset role;
  perform tests.login('past2@e.test');
  perform public.remove_registration(r2);
  perform tests.login('pastor@e.test');
  perform tests.eq((select count(*) from public.audit_log where table_name = 'event_registrations' and (old_data::text || coalesce(new_data::text, '')) ~ 'Ana|Bia|8199'), 0::bigint, 'auditoria sem dados pessoais');
end $$;
rollback;
