-- Escalas: o líder monta, a pessoa responde pelo link e ninguém vê o que não é seu.
begin;
do $$
declare v_org uuid; s_louvor uuid; s_midia uuid; p_ana uuid; p_beto uuid; f_vocal uuid; f_som uuid; r1 uuid; r2 uuid; r3 uuid; a1 uuid; t1 uuid; d date;
begin
  perform tests.new_user(e) from unnest(array['pastor@e.test','tes@e.test','louvor@e.test','midia@e.test']) e;
  perform tests.login('pastor@e.test');
  v_org := public.create_organization('Escalas Teste');
  d := app.org_today(v_org) + 7;
  select id into s_louvor from public.sectors where slug = 'adorai' and organization_id = v_org;
  select id into s_midia from public.sectors where slug = 'midia' and organization_id = v_org;
  select id into f_vocal from public.duty_roles where sector_id = s_louvor and name = 'Vocal';
  select id into f_som from public.duty_roles where sector_id = s_midia and name = 'Som';
  perform tests.eq((select count(*) from public.duty_roles where organization_id = v_org), 12::bigint, 'funções iniciais de louvor e mídia');
  perform public.invite_member(v_org, 'tes@e.test', 'tesoureiro');
  perform public.grant_access(v_org, tests.user_id('louvor@e.test'), 'Lia Louvor', null, 'lider_setor', s_louvor, null);
  perform public.grant_access(v_org, tests.user_id('midia@e.test'), 'Max Mídia', null, 'lider_setor', s_midia, null);
  p_ana := public.save_person(v_org, null, 'Ana Souza', '81988881234', null, null, 'membro', null, null, true, true, s_louvor, null);
  perform public.add_to_group(p_ana, s_midia, null);
  p_beto := public.save_person(v_org, null, 'Beto Lima', null, null, null, 'membro', null, null, true, true, s_midia, null);

  perform tests.login('louvor@e.test', 'aal1');
  r1 := public.create_roster(s_louvor, 'Culto de Celebração', d, '17:00', null, '[{"title":"Grande é o Senhor","key":"G"}]');
  a1 := public.assign_roster(r1, f_vocal, p_ana);
  perform tests.eq(public.assign_roster(r1, f_vocal, p_ana), null::uuid, 'não repete a mesma pessoa na mesma função');
  perform tests.throws(format('select public.assign_roster(%L,%L,%L)', r1, f_vocal, p_beto), 'não faz parte', 'só escala quem é do setor');
  perform tests.throws(format('select public.assign_roster(%L,%L,%L)', r1, f_som, p_ana), 'Função', 'função de outro setor é recusada');
  perform tests.throws(format('select public.create_roster(%L,%L,%L,%L,null)', s_midia, 'Intruso', d, '17:00'), 'não cuida', 'não cria em outro setor');
  perform tests.throws(format('select public.create_roster(%L,%L,%L,%L,null)', s_louvor, 'Ontem', d - 8, '17:00'), 'hoje em diante', 'não cria no passado');
  perform tests.throws(format('insert into public.duty_roles (organization_id, sector_id, name) values (%L,%L,%L)', v_org, s_midia, 'Intruso'), null, 'não cria função em outro setor');
  insert into public.duty_roles (organization_id, sector_id, name) values (v_org, s_louvor, 'Sax');
  perform tests.throws('update public.roster_people set status = ''confirmado''', 'denied', 'líder não responde no lugar da pessoa');
  perform tests.throws('insert into public.rosters (title) values (''x'')', 'denied', 'escala só nasce pela função');
  perform tests.throws('select * from public.people_unavailable', 'denied', 'ausências não são lidas direto');
  select token into t1 from public.roster_people where id = a1;

  -- outro líder
  perform tests.login('midia@e.test', 'aal1');
  perform tests.eq((select count(*) from public.rosters) + (select count(*) from public.roster_people), 0::bigint, 'líder não vê escala de outro setor');
  r2 := public.create_roster(s_midia, 'Culto de Celebração', d, '16:30', null);
  perform tests.eq((select reason from public.roster_conflicts(r2) where person_id = p_ana), 'já está em Adorai, 17:00', 'avisa que a pessoa já serve no dia');
  perform tests.eq((select count(*) from public.roster_conflicts(r1)), 0::bigint, 'conflitos só da própria escala');

  -- pessoa, sem login
  perform tests.login_anon();
  perform tests.eq(public.roster_by_token(t1) ->> 'role', 'Vocal', 'o link mostra a função');
  perform tests.eq(public.roster_by_token(t1) ? 'phone', false, 'o link não mostra telefone');
  perform tests.eq(public.roster_by_token(gen_random_uuid()), null::jsonb, 'link errado não mostra nada');
  perform tests.throws('select * from public.roster_people', 'denied', 'sem login não lê escalas');
  perform tests.throws(format('select public.assign_roster(%L,%L,%L)', r1, f_vocal, p_ana), 'denied', 'sem login não monta escala');
  perform public.answer_roster(t1, false, 'Viagem');
  perform public.set_unavailable(t1, d + 7, true);
  perform tests.throws(format('select public.set_unavailable(%L,%L,true)', t1, d - 30), '12 meses', 'ausência só de hoje em diante');
  perform tests.throws(format('select public.answer_roster(%L,true)', gen_random_uuid()), 'não está mais aberta', 'link errado não responde');

  perform tests.login('louvor@e.test', 'aal1');
  perform tests.eq((select status || ':' || note from public.roster_people where id = a1), 'recusado:Viagem', 'líder vê a resposta e o motivo');
  update public.roster_people set sent_at = now() where id = a1;
  update public.rosters set starts_at = '18:00' where id = r1;
  perform tests.eq((select status || ':' || (sent_at is null) from public.roster_people where id = a1), 'pendente:true', 'mudar o horário pede nova confirmação');
  r3 := public.create_roster(s_louvor, 'Cópia', d + 7, '17:00', null, '[]', r1);
  perform tests.eq((select count(*) from public.roster_people where roster_id = r3), 0::bigint, 'cópia pula quem não pode no dia');
  perform tests.eq((select reason from public.roster_conflicts(r3) where person_id = p_ana), 'avisou que não pode', 'líder vê o aviso de ausência');
  r3 := public.create_roster(s_louvor, 'Cópia 2', d + 14, '17:00', null, '[]', r1);
  perform tests.eq((select count(*) from public.roster_people where roster_id = r3 and status = 'pendente'), 1::bigint, 'cópia repete a equipe');
  delete from public.sector_people where sector_id = s_louvor and person_id = p_ana;
  perform tests.eq((select count(*) from public.roster_people), 0::bigint, 'quem sai do setor sai das próximas escalas');

  perform tests.login('tes@e.test'); perform public.accept_my_invitations();
  perform tests.eq((select count(*) from public.rosters) + (select count(*) from public.audit_log where table_name like 'roster%'), 0::bigint, 'financeiro não vê escalas');
  perform tests.login('pastor@e.test');
  perform tests.eq((select count(*) from public.rosters where organization_id = v_org), 4::bigint, 'administrador vê todas');
  perform tests.eq((select bool_or(new_data ? 'token' or new_data ? 'note') from public.audit_log where table_name = 'roster_people'), false, 'auditoria sem o código do link');
  delete from public.rosters where id = r1;
  perform tests.eq((select count(*) from public.rosters where id = r1), 0::bigint, 'apaga a escala');
end $$;
rollback;
