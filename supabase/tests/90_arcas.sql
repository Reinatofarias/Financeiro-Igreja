-- Arcas: o líder registra o encontro da sua arca e ninguém vê o que não é seu.
begin;
do $$
declare v_org uuid; k1 uuid; k2 uuid; p1 uuid; p2 uuid; p3 uuid; m1 uuid; m2 uuid; d date; v_vis uuid;
begin
  perform tests.new_user(e) from unnest(array['pastor@a.test','tes@a.test','lider1@a.test','lider2@a.test','sup@a.test','setor@a.test']) e;
  perform tests.login('pastor@a.test');
  v_org := public.create_organization('Arcas Teste');
  d := app.org_today(v_org);
  select id into k1 from public.arks where organization_id = v_org order by sort limit 1;
  select id into k2 from public.arks where organization_id = v_org order by sort offset 1 limit 1;
  perform public.invite_member(v_org, 'tes@a.test', 'tesoureiro');
  perform public.grant_access(v_org, tests.user_id('lider1@a.test'), 'Lia Um', null, 'lider_arca', null, k1);
  perform public.grant_access(v_org, tests.user_id('lider2@a.test'), 'Leo Dois', null, 'lider_arca', null, k2);
  perform public.grant_access(v_org, tests.user_id('sup@a.test'), 'Sara Super', null, 'supervisor_arcas', null, null);
  perform public.grant_access(v_org, tests.user_id('setor@a.test'), 'Saulo Setor', null, 'lider_setor', (select id from public.sectors where organization_id = v_org limit 1), null);
  delete from public.ark_people where organization_id = v_org;
  p1 := public.save_person(v_org, null, 'Ana Arca', null, null, null, 'membro', null, null, true, true, null, k1);
  p2 := public.save_person(v_org, null, 'Beto Arca', null, null, null, 'membro', null, null, true, true, null, k1);
  p3 := public.save_person(v_org, null, 'Caio Outra', null, null, null, 'membro', null, null, true, true, null, k2);

  perform tests.login('lider1@a.test');
  m1 := public.save_ark_meeting(k1, null, d - 7, 'Fé', 'Pedido de oração', 2, array[p1, p3], '[{"name":"Vera Visita","phone":"(81) 98888-0000"}]', true);
  perform tests.eq((select count(*) from public.ark_attendance where meeting_id = m1), 3::bigint, 'lista do dia: dois da arca e a visitante, sem gente de fora');
  perform tests.eq((select present || ':' || visitors || ':' || listed from public.ark_meeting_summary(v_org, d - 30)), '4:3:3', 'resumo conta visitantes sem cadastro');
  select id into v_vis from public.people where full_name = 'Vera Visita';
  perform tests.eq((select kind from public.people where id = v_vis), 'visitante', 'visitante entra no cadastro da arca');
  perform tests.throws(format('select public.save_ark_meeting(%L,null,%L,null,null,0,null)', k1, d - 7), 'já tem um encontro', 'um encontro por dia');
  perform tests.throws(format('select public.save_ark_meeting(%L,null,%L,null,null,0,null)', k1, d + 1), 'ainda não chegou', 'não registra no futuro');
  perform tests.throws(format('select public.save_ark_meeting(%L,null,%L,null,null,0,null)', k2, d), 'não cuida', 'não registra em outra arca');
  perform tests.throws(format('select public.save_ark_meeting(%L,null,%L,null,null,0,null,%L,false)', k1, d, '[{"name":"Sem Ok"}]'), 'autorizou', 'visitante exige autorização');
  perform tests.eq((select count(*) from public.ark_meetings), 1::bigint, 'erro não deixa encontro pela metade');
  perform tests.throws('insert into public.ark_meetings (on_date) values (current_date)', 'denied', 'encontro só nasce pela função');
  perform tests.throws('update public.ark_attendance set present = true', 'denied', 'presença só muda pela função');

  -- alterar: quem entrou depois não vira falta no encontro antigo; quem saiu continua no histórico
  perform public.save_person(v_org, null, 'Nina Nova', null, null, null, 'membro', null, null, true, true, null, k1);
  delete from public.ark_people where ark_id = k1 and person_id = p1;
  perform public.save_ark_meeting(k1, m1, d - 7, 'Fé', null, 0, array[p1, p2]);
  perform tests.eq((select count(*) || ':' || count(*) filter (where present) from public.ark_attendance where meeting_id = m1), '3:2', 'edição mantém a lista do dia');
  perform tests.eq((select present from public.ark_attendance where meeting_id = m1 and person_id = v_vis), false, 'desmarca a visitante');

  -- outro líder
  perform tests.login('lider2@a.test');
  perform tests.eq((select count(*) from public.ark_meetings) + (select count(*) from public.ark_attendance) + (select count(*) from public.ark_meeting_summary(v_org, d - 30)), 0::bigint, 'líder não vê outra arca');
  perform tests.throws(format('select public.save_ark_meeting(%L,%L,%L,null,null,0,null)', k2, m1, d), 'não encontrado', 'não altera encontro de outra arca pela sua');
  delete from public.ark_meetings where id = m1;
  m2 := public.save_ark_meeting(k2, null, d, null, null, 0, array[p3]);

  perform tests.login('setor@a.test');
  perform tests.eq((select count(*) from public.ark_meetings) + (select count(*) from public.ark_meeting_summary(v_org, d - 30)), 0::bigint, 'líder de setor não vê arcas');
  perform tests.login('tes@a.test'); perform public.accept_my_invitations();
  perform tests.eq((select count(*) from public.ark_meetings) + (select count(*) from public.audit_log where table_name like 'ark%'), 0::bigint, 'financeiro não vê arcas');
  perform tests.login('sup@a.test');
  perform tests.eq((select count(*) from public.ark_meeting_summary(v_org, d - 30)), 2::bigint, 'supervisor vê todas');
  perform tests.login('pastor@a.test');
  perform tests.eq((select count(*) from public.ark_meeting_summary(v_org, d - 30)), 2::bigint, 'administrador vê todas e o outro líder não apagou nada');
  perform tests.eq((select bool_or(new_data ? 'notes') from public.audit_log where table_name = 'ark_meetings'), false, 'auditoria sem o recado');
  delete from public.ark_meetings where id = m2;
  perform tests.eq((select count(*) from public.ark_attendance where meeting_id = m2), 0::bigint, 'apagar o encontro leva a presença');
end $$;
rollback;
