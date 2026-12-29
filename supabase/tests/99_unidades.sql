-- Unidades e pastores: presidente vê todas, local só a dele, auxiliar vê o mesmo que o local e não exclui.
begin;
do $$
declare
  v_org uuid; u1 uuid; u2 uuid; k1 uuid; k2 uuid; a1 uuid; a2 uuid; c2 uuid; ad1 uuid; ad2 uuid; p1 uuid; p2 uuid; v2 uuid; e1 uuid; e2 uuid; kid1 uuid; kid2 uuid; m2 uuid; r2 uuid; x uuid; g uuid; d date; j jsonb;
  who text; t text;
begin
  perform tests.new_user(q) from unnest(array['adm@u.test','pres@u.test','loc1@u.test','loc2@u.test','aux2@u.test','sup2@u.test','cons2@u.test','lider1@u.test','fora@u.test']) q;
  perform tests.login('fora@u.test'); perform public.create_organization('Outra U');
  perform tests.login('adm@u.test'); v_org := public.create_organization('Unidades Teste'); d := app.org_today(v_org);
  select id into u1 from public.units where organization_id = v_org;
  perform tests.eq((select count(*) from public.sectors where organization_id = v_org and unit_id = u1), 12::bigint, 'os setores iniciais ficam na sede');
  u2 := public.save_unit(v_org, null, 'Congregação Norte', true);
  perform tests.eq((select count(*) from public.sectors where unit_id = u2), 12::bigint, 'a unidade nova copia os setores');
  perform tests.eq((select count(*) from public.duty_roles f join public.sectors s on s.id = f.sector_id where s.unit_id = u2), 12::bigint, 'e as funções das escalas');
  perform tests.throws(format('select public.save_unit(%L,null,%L,false)', v_org, 'congregação norte'), 'Já existe', 'nome de unidade não se repete');
  perform tests.throws(format('select public.set_unit_active(%L,%L,false)', v_org, u1), 'sede', 'a sede não se desativa');

  select id into k1 from public.sectors where unit_id = u1 and base = 'kids'; select id into k2 from public.sectors where unit_id = u2 and base = 'kids';
  select id into ad1 from public.sectors where unit_id = u1 and base = 'adorai'; select id into ad2 from public.sectors where unit_id = u2 and base = 'adorai';
  select id into c2 from public.sectors where unit_id = u2 and base = 'consolidacao';
  select id into a1 from public.arks where unit_id = u1 order by sort limit 1;

  perform tests.throws(format('select public.grant_level(%L,%L,%L,null,%L,null,null,null,false)', v_org, tests.user_id('loc1@u.test'), 'Local', 'pastor_local'), 'unidade', 'pastor local precisa de unidade');
  perform public.grant_level(v_org, tests.user_id('pres@u.test'), 'Presidente', null, 'pastor_presidente', null, null, null, false);
  perform public.grant_level(v_org, tests.user_id('loc1@u.test'), 'Local Um', null, 'pastor_local', u1, null, null, false);
  perform public.grant_level(v_org, tests.user_id('loc2@u.test'), 'Local Dois', null, 'pastor_local', u2, null, null, false);
  perform public.grant_level(v_org, tests.user_id('aux2@u.test'), 'Auxiliar Dois', null, 'pastor_auxiliar', u2, null, null, false);
  perform public.grant_level(v_org, tests.user_id('sup2@u.test'), 'Supervisor Dois', null, 'supervisor_arcas', u2, null, null, false);
  perform public.grant_level(v_org, tests.user_id('cons2@u.test'), 'Consolida Dois', null, 'lider_setor', null, c2, null, false);
  perform public.grant_level(v_org, tests.user_id('lider1@u.test'), 'Líder Um', null, 'lider_setor', null, ad1, null, false);
  perform tests.eq((select unit_id from public.access_grants where user_id = tests.user_id('cons2@u.test')), u2, 'o líder herda a unidade do setor');
  perform tests.eq((select count(*) from public.access_grants where organization_id = v_org and pastor_rank = 'presidente' and unit_id is null), 1::bigint, 'presidente cuida de todas');
  -- o administrador escolhe a unidade no alto da tela
  select name into t from public.arks where id = a1;
  perform set_config('request.headers', json_build_object('x-unit', u2)::text, true);
  a2 := public.save_group(v_org, 'arca', null, t, null, '#112233');
  perform tests.eq((select count(*) from public.arks where organization_id = v_org), 1::bigint, 'a escolha da unidade filtra as arcas');
  perform set_config('request.headers', '', true);
  perform tests.eq((select count(*) from public.arks where organization_id = v_org), 7::bigint, 'sem escolha, o administrador vê todas');

  -- cada pastor local cadastra na própria unidade
  perform tests.login('loc1@u.test');
  p1 := public.save_person(v_org, null, 'Pessoa Sede', '81988880001', null, null, 'membro', null, null, true);
  e1 := public.save_event(null, v_org, 'Evento Sede', null, null, d + 1, '19:00', null, null, null, true, null);
  kid1 := public.save_kid(null, v_org, 'Criança Sede', d - 2000, null, 'Mãe Sede', '81988881111', null, true, true);
  -- cabeçalho com unidade alheia não dá acesso nem muda o lugar do cadastro
  perform set_config('request.headers', json_build_object('x-unit', u2)::text, true);
  perform tests.eq((select count(*) from public.people where unit_id = u2), 0::bigint, 'pedir outra unidade não abre os dados dela');
  x := public.save_person(v_org, null, 'Pessoa Teimosa', null, null, null, 'membro', null, null, true);
  perform set_config('request.headers', '', true);
  perform tests.eq((select unit_id from public.people where id = x), u1, 'cadastro fica na unidade de quem cadastrou');

  perform tests.login('loc2@u.test');
  p2 := public.save_person(v_org, null, 'Pessoa Norte', '81988880002', null, null, 'membro', null, null, true, true, null, a2);
  v2 := public.save_person(v_org, null, 'Visitante Norte', '81988880003', null, null, 'visitante', null, null, true);
  e2 := public.save_event(null, v_org, 'Evento Norte', null, null, d + 1, '19:00', null, null, ad2, true, null);
  kid2 := public.save_kid(null, v_org, 'Criança Norte', d - 2000, null, 'Mãe Norte', '81988882222', null, true, true);
  m2 := public.save_ark_meeting(a2, null, d, 'Tema', null, 0, array[p2], '[]', true);
  perform public.add_prayer_request(a2, p2, 'Pedido do Norte');
  r2 := public.create_roster(ad2, 'Culto Norte', d + 2, '18:00', null, null, null);
  perform public.kid_enter(kid2);
  perform tests.eq((select unit_id from public.people where id = p2), u2, 'pessoa nasce na congregação');

  -- ---------------------------------------------------------------- isolamento
  perform tests.login('loc1@u.test');
  foreach t in array array['people', 'arks', 'sectors', 'events', 'kids', 'kid_checkins', 'visitor_journeys'] loop
    execute format('select id from public.%I where unit_id = $1 limit 1', t) into x using u2;
    perform tests.eq(x, null::uuid, 'local da sede não vê ' || t || ' do Norte');
  end loop;
  perform tests.eq((select count(*) from public.ark_meetings) + (select count(*) from public.prayer_requests) + (select count(*) from public.rosters) + (select count(*) from public.ark_people), 0::bigint, 'nem encontros, orações e escalas');
  perform tests.eq((select count(*) from public.find_people(v_org, 'Norte')), 0::bigint, 'a busca de pessoas não atravessa a unidade');
  perform tests.eq((select count(*) from public.search_all(v_org, 'Norte')), 0::bigint, 'nem a busca única');
  perform tests.eq((select count(*) from public.church_leaders(v_org) where full_name like '%Dois'), 0::bigint, 'nem a lista de líderes');
  perform tests.eq((select count(*) from public.journey_owners(v_org) where full_name like '%Dois'), 0::bigint, 'nem quem cuida de visitantes');
  perform tests.eq((select count(*) from public.kid_links(v_org) where kid_id = kid2), 0::bigint, 'nem os links do Kids');
  perform tests.eq((select count(*) from public.event_people(e2)) + (select count(*) from public.event_totals(v_org) where event_id = e2), 0::bigint, 'nem as inscrições');
  j := public.pastor_report(v_org, d);
  perform tests.eq((j -> 'now' ->> 'meetings')::int + (j -> 'now' ->> 'visitors')::int + (j -> 'now' ->> 'kids')::int + (j -> 'now' ->> 'prayers')::int, 0, 'o relatório da sede não soma o Norte');
  perform tests.eq(jsonb_array_length(j -> 'arks'), 6, 'e lista só as arcas da sede');
  perform tests.throws(format('select public.save_person(%L,%L,%L,null,null,null,%L,null,null,true)', v_org, p2, 'Mudei', 'membro'), 'permissão', 'não altera pessoa do Norte');
  perform tests.throws(format('select public.add_to_group(%L,%L,null)', p2, ad1), 'não encontrada', 'não puxa pessoa do Norte para o setor');
  perform tests.throws(format('select public.set_event_status(%L,%L)', e2, 'publicado'), 'Só administradores', 'não publica evento do Norte');
  perform tests.throws(format('select public.save_event(%L,%L,%L,null,null,%L,%L,null,null,null,true,null)', e2, v_org, 'Mudei', d + 1, '19:00'), 'Só administradores', 'não altera evento do Norte');
  perform tests.throws(format('select public.save_event(null,%L,%L,null,null,%L,%L,null,null,%L,true,null)', v_org, 'Meu', d + 1, '19:00', ad2), 'sua unidade', 'não usa setor do Norte no evento');
  perform tests.throws(format('select public.delete_event(%L)', e2), 'Só administradores', 'não exclui evento do Norte');
  perform tests.throws(format('select public.kid_check_in(%L)', kid2), 'não cuida', 'não registra criança do Norte');
  perform tests.throws(format('select public.delete_kid(%L)', kid2), 'não cuida', 'não exclui criança do Norte');
  perform tests.throws(format('select public.create_roster(%L,%L,%L,%L,null,null,null)', ad2, 'Escala', d + 3, '18:00'), null, 'não cria escala no Norte');
  perform tests.throws(format('select public.save_unit(%L,null,%L,false)', v_org, 'Minha'), 'permissão', 'pastor não cria unidade');
  perform tests.throws(format('select public.move_unit(%L,%L,%L,%L)', v_org, 'pessoa', p1, u2), 'permissão', 'nem leva pessoa para outra');
  perform tests.throws(format('select public.grant_level(%L,%L,%L,null,%L,null,null,null,false)', v_org, tests.user_id('loc1@u.test'), 'Eu', 'pastor_presidente'), 'permissão', 'nem se promove');
  perform tests.throws(format('select public.grant_access(%L,%L,%L,null,%L)', v_org, tests.user_id('loc1@u.test'), 'Eu', 'pastor_presidente'), 'permissão', 'nem pelo caminho antigo');

  -- supervisor e líderes do Norte
  perform tests.login('sup2@u.test');
  perform tests.eq((select array_agg(id) from public.arks), array[a2], 'supervisor da unidade vê só as arcas dela');
  perform tests.eq((select count(*) from public.ark_meetings), 1::bigint, 'e os encontros');
  perform tests.login('cons2@u.test');
  perform tests.eq((select count(*) from public.visitor_journeys), 1::bigint, 'Consolidação do Norte cuida dos visitantes do Norte');
  perform tests.eq((select entered from public.visitor_summary(v_org, d - 1)), 1, 'e só deles no resumo');
  perform tests.login('lider1@u.test');
  perform tests.eq((select count(*) from public.sectors where unit_id = u2), 0::bigint, 'líder da sede não vê setores do Norte');

  -- auxiliar: vê o que o local vê, mas não exclui
  foreach who in array array['loc2@u.test', 'aux2@u.test'] loop
    perform tests.login(who);
    perform tests.eq((select count(*) from public.people where id in (p2, v2)) + (select count(*) from public.events) + (select count(*) from public.kids) + (select count(*) from public.prayer_requests)
      + (select count(*) from public.rosters) + (select count(*) from public.ark_meetings) + (select count(*) from public.visitor_journeys), 8::bigint, who || ' vê tudo da unidade');
    perform tests.eq((select count(*) from public.people where unit_id = u1), 0::bigint, who || ' não vê a sede');
  end loop;
  delete from public.rosters where id = r2; delete from public.ark_meetings where id = m2; delete from public.prayer_requests;
  perform tests.eq((select count(*) from public.rosters) + (select count(*) from public.ark_meetings) + (select count(*) from public.prayer_requests), 3::bigint, 'auxiliar não exclui escala, encontro nem oração');
  perform tests.throws(format('select public.delete_event(%L)', e2), 'Só administradores', 'nem evento');
  perform tests.throws(format('select public.delete_item(%L,%L)', 'visitante', (select id from public.visitor_journeys)), 'Só quem organiza', 'nem visitante');
  perform tests.login('loc2@u.test');
  delete from public.rosters where id = r2;
  perform tests.eq((select count(*) from public.rosters), 0::bigint, 'o local exclui');

  -- presidente
  perform tests.login('pres@u.test');
  perform tests.eq((select count(distinct unit_id) from public.people), 2::bigint, 'presidente vê as duas unidades');
  perform tests.eq((public.pastor_report(v_org, d) -> 'now' ->> 'kids')::int, 1, 'e o relatório somado');
  perform set_config('request.headers', json_build_object('x-unit', u1)::text, true);
  perform tests.eq((select count(*) from public.people where unit_id = u2) + (select count(*) from public.rosters) + (select count(*) from public.ark_meetings) + (select count(*) from public.events where unit_id = u2), 0::bigint, 'ou só a que escolher');
  perform tests.eq((public.pastor_report(v_org, d) -> 'now' ->> 'kids')::int, 0, 'inclusive no relatório');
  perform set_config('request.headers', json_build_object('x-unit', 'lixo')::text, true);
  perform tests.eq((select count(distinct unit_id) from public.people), 2::bigint, 'cabeçalho inválido é ignorado');
  perform set_config('request.headers', '', true);
  perform tests.throws(format('select public.set_unit_active(%L,%L,false)', v_org, u2), 'permissão', 'presidente que não é administrador não desativa unidade');

  -- mudar nível e levar para outra unidade
  perform tests.login('adm@u.test');
  select id into g from public.access_grants where user_id = tests.user_id('aux2@u.test') and revoked_at is null;
  perform public.change_level(v_org, tests.user_id('aux2@u.test'), g, 'pastor_local', u1, null, null, false, false);
  perform tests.eq((select pastor_rank || (unit_id = u1)::text from public.access_grants where user_id = tests.user_id('aux2@u.test') and revoked_at is null), 'localtrue', 'auxiliar vira local de outra unidade');
  perform tests.throws(format('select public.move_unit(%L,%L,%L,%L)', v_org, 'arca', a2, u1), 'Já existe', 'não junta duas arcas de mesmo nome');
  perform public.move_unit(v_org, 'pessoa', v2, u1);
  perform tests.login('loc1@u.test');
  perform tests.eq((select count(*) from public.visitor_journeys where person_id = v2), 1::bigint, 'o visitante leva a jornada para a nova unidade');
  perform tests.login('adm@u.test');
  perform tests.throws(format('select public.set_unit_active(%L,%L,false)', v_org, u2), 'Ainda há', 'unidade com líderes não se desativa');

  -- avisos: cada um recebe o da própria unidade
  perform tests.logout();
  perform tests.eq((select array_agg(z order by z) from app.visitor_team(u2) z), (select array_agg(z order by z) from unnest(array[tests.user_id('adm@u.test'), tests.user_id('loc2@u.test'), tests.user_id('cons2@u.test')]) z), 'visitante do Norte avisa a equipe do Norte');
  update public.events set status = 'publicado', sector_id = null where id = e2;
  insert into public.push_devices (user_id, endpoint, p256dh, auth) select tests.user_id(q), 'https://fcm.googleapis.com/fcm/send/' || q, repeat('a', 87), repeat('b', 22) from unnest(array['loc1@u.test','loc2@u.test','pres@u.test']) q;
  perform tests.eq((select string_agg(split_part(endpoint, '/', 6), ',' order by endpoint) from public.claim_daily_notices() where kind = 'evento_vespera'), 'loc2@u.test,pres@u.test', 'véspera do evento avisa o presidente e o pastor da unidade');
  perform public.claim_visitor_reminders(); perform public.visitor_manager_devices();
  perform tests.eq((select count(*) from public.public_units()) > 0, true, 'lista pública de unidades');
  perform tests.login_anon();
  perform tests.throws('select * from public.public_units()', 'permission denied', 'só o servidor lê a lista pública');
  perform tests.throws(format('select app.main_unit(%L)', v_org), 'permission denied', 'funções internas fechadas');
end $$;
rollback;
