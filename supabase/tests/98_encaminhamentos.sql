-- Encaminhar pessoas para um setor: quem pode, quem vê e o sigilo do Libertai.
begin;
grant usage on schema tests to service_role;
grant execute on all functions in schema tests to service_role;
do $$
declare v_org uuid; k uuid; k2 uuid; sa uuid; sl uuid; p uuid; r uuid; r2 uuid;
begin
  perform tests.new_user(e) from unnest(array['pastor@e.test','lider@e.test','outro@e.test','adorai@e.test','libertai@e.test','fora@e.test']) e;
  perform tests.login('fora@e.test');
  perform tests.login('pastor@e.test');
  v_org := public.create_organization('Encaminhar Teste');
  select id into k from public.arks where organization_id = v_org order by sort limit 1;
  select id into k2 from public.arks where organization_id = v_org order by sort offset 1 limit 1;
  select id into sa from public.sectors where organization_id = v_org and slug = 'adorai';
  select id into sl from public.sectors where organization_id = v_org and slug = 'libertai';
  perform public.grant_access(v_org, tests.user_id('lider@e.test'), 'Lia Arca', null, 'lider_arca', null, k);
  perform public.grant_access(v_org, tests.user_id('outro@e.test'), 'Leo Arca', null, 'lider_arca', null, k2);
  perform public.grant_access(v_org, tests.user_id('adorai@e.test'), 'Ada Louvor', null, 'lider_setor', sa, null);
  perform public.grant_access(v_org, tests.user_id('libertai@e.test'), 'Libe Cura', null, 'lider_setor', sl, null);
  perform tests.login('lider@e.test');
  p := public.save_person(v_org, null, 'Rui Ovelha', '81999990000', null, null, 'membro', null, null, true, true, null, k);

  perform tests.login('adorai@e.test');
  perform tests.eq((select count(*) from public.people where id = p), 0::bigint, 'setor ainda não vê a pessoa');
  perform tests.login('outro@e.test');
  perform tests.throws(format('select public.refer_person(%L,%L,null)', sa, p), 'não cuida', 'outro líder não encaminha');
  perform tests.login('fora@e.test');
  perform tests.throws(format('select public.refer_person(%L,%L,null)', sa, p), 'não cuida', 'nem quem é de fora');

  perform tests.login('lider@e.test');
  perform tests.throws(format('select public.refer_person(%L,%L,%L)', sl, p, 'assunto'), 'Libertai', 'Libertai não guarda o assunto');
  r := public.refer_person(sa, p, ' Quer cantar ');
  r2 := public.refer_person(sl, p, '  ');
  perform tests.throws(format('select public.refer_person(%L,%L,null)', sa, p), 'já foi', 'não repete');
  perform tests.eq((select count(*) from public.sector_referrals), 2::bigint, 'quem encaminhou acompanha');
  perform tests.throws(format('select public.move_referral(%L,%L)', r, 'concluido'), 'não cuida', 'mas não conclui pelo setor');
  perform tests.throws('update public.sector_referrals set status = ''atendendo''', 'denied', 'situação só muda pela função');

  perform tests.login('adorai@e.test');
  perform tests.eq((select note from public.sector_referrals), 'Quer cantar', 'setor vê só o seu');
  perform tests.eq((select full_name from public.people where id = p), 'Rui Ovelha', 'e a pessoa');
  perform tests.throws(format('select public.move_referral(%L,%L)', r2, 'atendendo'), 'não cuida', 'não mexe no de outro setor');
  perform tests.throws(format('select public.move_referral(%L,%L)', r, 'aberto'), 'inválida', 'situação inválida');
  perform public.move_referral(r, 'atendendo');
  perform tests.eq((select taken_by from public.sector_referrals), tests.user_id('adorai@e.test'), 'guarda quem atendeu');
  perform tests.login('lider@e.test');
  perform tests.throws(format('select public.move_referral(%L,%L)', r, 'cancelado'), 'não cuida', 'depois de atendido não cancela');
  perform public.move_referral(r2, 'cancelado');
  perform tests.login('libertai@e.test');
  perform tests.eq((select count(*) from public.people where id = p), 0::bigint, 'cancelado: setor deixa de ver');
  perform tests.login('adorai@e.test');
  perform public.move_referral(r, 'concluido');
  perform tests.eq((select count(*) from public.people where id = p), 0::bigint, 'concluído: setor deixa de ver');
  perform tests.throws(format('select public.move_referral(%L,%L)', r, 'atendendo'), 'encerrado', 'não reabre');
  perform tests.login('lider@e.test');
  perform tests.eq((select status from public.sector_referrals where id = r), 'concluido', 'quem encaminhou vê o resultado');
  perform tests.eq(public.refer_person(sa, p, null) is not null, true, 'pode encaminhar de novo');
  perform tests.throws(format('select * from public.push_devices_of_sector(%L)', sa), 'denied', 'celulares só para o servidor');

  perform tests.login('pastor@e.test');
  perform tests.eq((select count(*) from public.sector_referrals), 3::bigint, 'administrador vê todos');
  perform tests.eq((select count(*) from public.audit_log where table_name = 'sector_referrals' and (new_data ? 'note' or new_data ? 'person_id')), 0::bigint, 'histórico sem recado nem pessoa');
  perform tests.login_anon();
  perform tests.throws('select * from public.sector_referrals', 'denied', 'sem login não lê');
end $$;
rollback;
