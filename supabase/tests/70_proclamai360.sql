-- Proclamai360: cada líder vê só a sua parte, e ninguém da liderança enxerga o financeiro.
begin;
do $$
declare
  v_all bigint; v_org uuid; s_louvor uuid; s_midia uuid; a_pao uuid; a_sinai uuid; p_ana uuid; p_beto uuid; g uuid;
begin
  perform tests.new_user(e) from unnest(array['pastor@p.test','tes@p.test','louvor@p.test','pao@p.test','sup@p.test','fora@p.test']) e;
  perform tests.login('pastor@p.test');
  v_org := public.create_organization('Proclamai Teste');
  perform tests.eq((select count(*) from public.sectors where organization_id = v_org), 12::bigint, '12 setores criados');
  perform tests.eq((select count(*) from public.arks where organization_id = v_org), 6::bigint, '6 arcas criadas');
  select id into s_louvor from public.sectors where slug = 'adorai' and organization_id = v_org;
  select id into s_midia from public.sectors where slug = 'midia' and organization_id = v_org;
  select id into a_pao from public.arks where slug = 'pao' and organization_id = v_org;
  select id into a_sinai from public.arks where slug = 'sinai' and organization_id = v_org;
  perform public.create_financial_account(v_org, 'Banco', 'banco', 'manual', '2020-01-01');

  perform public.invite_member(v_org, 'tes@p.test', 'tesoureiro');
  perform public.grant_access(v_org, tests.user_id('louvor@p.test'), 'Lia Louvor', '81 99999-0001', 'lider_setor', s_louvor, null);
  perform public.grant_access(v_org, tests.user_id('pao@p.test'), 'Pedro Pão', null, 'lider_arca', null, a_pao);
  perform public.grant_access(v_org, tests.user_id('sup@p.test'), 'Sara Sup', null, 'supervisor_arcas');
  perform tests.throws(format('select public.grant_access(%L,%L,%L,null,%L,%L,null)', v_org, tests.user_id('louvor@p.test'), 'x', 'lider_arca', s_louvor), null, 'nível e escopo precisam combinar');
  p_ana := public.save_person(v_org, null, 'Ana Souza', '(81) 98888-1234', 'ANA@x.test', '1990-05-01', 'membro', null, null, true, true, s_louvor, null);
  p_beto := public.save_person(v_org, null, 'Beto Lima', null, null, null, 'membro', null, null, true, true, null, a_sinai);
  perform tests.eq((select phone from public.people where id = p_ana), '81988881234', 'telefone só com números');
  perform tests.throws(format('select public.save_person(%L,null,%L,null,null,(now() - interval %L)::date,%L,null,null,true)', v_org, 'Criança', '5 years', 'membro'), 'responsável', 'criança exige responsável');
  perform tests.throws(format('select public.save_person(%L,null,%L,null,null,null,%L,null,null,false)', v_org, 'Sem Ok', 'membro'), 'autorizou', 'cadastro exige autorização');

  -- administrador sem MFA
  perform tests.login('pastor@p.test', 'aal1');
  perform tests.eq((select count(*) from public.people), 0::bigint, 'administrador sem MFA não vê pessoas');
  perform tests.throws(format('select public.user_for_access(%L, %L)', v_org, 'a@a.test'), 'MFA', 'criar acesso exige MFA');

  -- líder do louvor
  -- duas etapas: opcionais para o líder, mas quem ativou precisa do código
  perform tests.logout();
  insert into auth.mfa_factors (user_id, status) values (tests.user_id('louvor@p.test'), 'verified'), (tests.user_id('pao@p.test'), 'unverified');
  perform tests.login('louvor@p.test', 'aal1');
  perform tests.eq(public.my_mfa_pending(), true, 'quem ativou precisa do código');
  perform tests.eq((select count(*) from public.people where user_id is distinct from auth.uid()), 0::bigint, 'com autenticador e sem código não vê pessoas');
  perform tests.eq((select count(*) from public.church_leaders(v_org)), 0::bigint, 'com autenticador e sem código não vê a liderança');
  perform tests.throws(format('select * from public.find_people(%L, %L)', v_org, 'ana'), 'permissão', 'com autenticador e sem código não busca pessoas');
  perform tests.throws(format('select public.add_to_group(%L,%L,null)', p_beto, s_louvor), 'não cuida', 'com autenticador e sem código não altera o setor');
  perform tests.login('louvor@p.test');
  perform tests.eq(public.my_mfa_pending(), false, 'com o código, segue');
  perform tests.login('pao@p.test', 'aal1');
  perform tests.eq(public.my_mfa_pending(), false, 'sem autenticador ativo, entra só com a senha');
  perform tests.login('pastor@p.test', 'aal1');
  perform tests.eq(public.my_mfa_pending(), true, 'administrador sempre precisa do código');

  -- só duas pessoas administram
  perform tests.login('pastor@p.test');
  perform public.invite_member(v_org, 'segundo@p.test', 'admin');
  perform tests.throws(format('select public.invite_member(%L,%L,%L)', v_org, 'terceiro@p.test', 'admin'), 'dois administradores', 'não convida um terceiro administrador');
  perform tests.new_user('segundo@p.test'); perform tests.new_user('terceiro@p.test');
  perform tests.login('segundo@p.test'); perform public.accept_my_invitations();
  perform tests.login('pastor@p.test');
  perform public.invite_member(v_org, 'terceiro@p.test', 'operador');
  perform tests.login('terceiro@p.test'); perform public.accept_my_invitations();
  perform tests.login('pastor@p.test');
  perform tests.throws(format('select public.update_member(%L,%L,true)', (select id from public.memberships where user_id = tests.user_id('terceiro@p.test')), 'admin'), 'dois administradores', 'não promove um terceiro administrador');
  perform public.update_member((select id from public.memberships where user_id = tests.user_id('segundo@p.test')), 'auditor', true);
  perform public.update_member((select id from public.memberships where user_id = tests.user_id('terceiro@p.test')), 'admin', true);

  perform tests.login('louvor@p.test');
  perform tests.eq((select string_agg(full_name, ',' order by full_name) from public.people), 'Ana Souza,Lia Louvor', 'líder de setor vê só o seu setor');
  perform tests.eq((select count(*) from public.financial_accounts), 0::bigint, 'líder não vê contas do financeiro');
  perform tests.eq((select count(*) from public.categories), 0::bigint, 'líder não vê categorias');
  perform tests.eq((select count(*) from public.memberships), 0::bigint, 'líder não vê os acessos do financeiro');
  perform tests.eq((select count(*) from public.audit_log), 0::bigint, 'líder não vê auditoria');
  perform tests.eq((select count(*) from public.access_grants), 1::bigint, 'líder vê só o próprio acesso');
  perform tests.eq((select count(*) from public.ark_people), 0::bigint, 'líder de setor não vê membros das arcas');
  perform tests.eq((select count(*) from public.sectors), 12::bigint, 'nomes dos setores são visíveis');
  perform tests.eq((select phone_end from public.find_people(v_org, 'beto')), null, 'busca acha pessoa sem expor o telefone');
  perform public.add_to_group(p_beto, s_louvor, null);
  perform tests.eq((select count(*) from public.people), 3::bigint, 'pessoa adicionada passa a aparecer');
  perform tests.throws(format('select public.add_to_group(%L,%L,null)', p_beto, s_midia), 'não cuida', 'não mexe em outro setor');
  perform tests.throws(format('select public.save_person(%L,null,%L,null,null,null,%L,null,null,true,true,null,%L)', v_org, 'Intruso', 'membro', a_pao), 'não cuida', 'não cadastra em arca alheia');
  perform tests.throws(format('select public.grant_access(%L,%L,%L,null,%L)', v_org, auth.uid(), 'x', 'supervisor_arcas'), 'permissão', 'líder não aumenta o próprio acesso');
  perform tests.throws('insert into public.access_grants (organization_id) values (gen_random_uuid())', 'denied', 'ninguém grava acesso direto');
  perform tests.throws('update public.people set full_name = ''x''', 'denied', 'ninguém altera pessoa direto');

  -- líder de arca e supervisor
  perform tests.login('pao@p.test', 'aal1');
  perform tests.eq((select count(*) from public.people), 1::bigint, 'líder de arca vê só a sua arca');
  perform tests.throws(format('select public.save_person(%L,%L,%L,null,null,null,%L,null,null,true)', v_org, p_ana, 'Trocado', 'membro'), 'permissão', 'não altera pessoa de fora');
  perform public.update_ark(a_pao, 'Rua Nova, 1', null, 3::smallint, '19:30');
  perform tests.throws(format('select public.update_ark(%L,null,null,null,null)', a_sinai), 'não cuida', 'não altera outra arca');
  perform tests.login('sup@p.test');
  perform tests.eq((select count(*) from public.people), 3::bigint, 'supervisor vê as pessoas de todas as arcas');

  -- tesoureiro: financeiro sim, pessoas não
  perform tests.login('tes@p.test'); perform public.accept_my_invitations();
  perform tests.eq((select count(*) from public.people), 0::bigint, 'tesoureiro não vê pessoas');
  perform tests.eq((select count(*) from public.audit_log where table_name in ('people', 'access_grants')), 0::bigint, 'tesoureiro não vê auditoria da gestão');
  perform tests.eq((select count(*) > 0 from public.audit_log), true, 'tesoureiro continua vendo a do financeiro');
  perform tests.throws(format('select * from public.find_people(%L, %L)', v_org, 'ana'), 'permissão', 'tesoureiro não busca pessoas');

  -- sem acesso
  perform tests.login('fora@p.test');
  perform tests.eq((select count(*) from public.sectors) + (select count(*) from public.organizations), 0::bigint, 'sem acesso não vê nada');
  perform tests.eq((select count(*) from public.church_leaders(v_org)), 0::bigint, 'sem acesso não vê líderes');

  -- um líder por área, com auxiliares
  perform tests.login('pastor@p.test');
  perform tests.throws(format('select public.grant_access(%L,%L,%L,null,%L,%L,null)', v_org, tests.user_id('fora@p.test'), 'Davi', 'lider_setor', s_louvor), 'Já existe um líder', 'só um líder por setor');
  perform tests.throws(format('select public.grant_access(%L,%L,%L,null,%L,null,null,true)', v_org, tests.user_id('fora@p.test'), 'Davi', 'supervisor_arcas'), null, 'supervisor não tem auxiliar');
  g := public.grant_access(v_org, tests.user_id('fora@p.test'), 'Davi Auxiliar', null, 'lider_setor', s_louvor, null, true);
  perform tests.eq((select string_agg(full_name || ' ' || is_helper, ', ') from public.church_leaders(v_org) where sector_id = s_louvor), 'Lia Louvor false, Davi Auxiliar true', 'líder antes do auxiliar');
  perform tests.login('fora@p.test');
  perform tests.eq(app.leads_sector(s_louvor) and not app.leads_sector(s_midia), true, 'auxiliar cuida só do seu setor');
  perform tests.throws(format('select public.make_leader(%L)', g), null, 'auxiliar não se torna líder sozinho');
  perform tests.login('pastor@p.test');
  perform public.make_leader(g);
  perform tests.eq((select string_agg(full_name || ' ' || is_helper, ', ') from public.church_leaders(v_org) where sector_id = s_louvor), 'Davi Auxiliar false, Lia Louvor true', 'troca o líder e mantém o anterior como auxiliar');

  -- pastor: cuida da igreja inteira, sem criar usuários nem ver o financeiro
  perform tests.new_user('pr2@p.test'); perform tests.new_user('pr3@p.test');
  perform tests.login('pastor@p.test');
  perform public.grant_access(v_org, tests.user_id('pr2@p.test'), 'Pastor Dois', null, 'pastor');
  perform public.grant_access(v_org, tests.user_id('pr3@p.test'), 'Pastor Três', null, 'pastor');
  perform tests.eq((select count(*) from public.church_leaders(v_org) where level = 'pastor'), 2::bigint, 'pode haver vários pastores');
  perform tests.throws(format('select public.grant_access(%L,%L,%L,null,%L,%L)', v_org, tests.user_id('pr2@p.test'), 'x', 'pastor', s_louvor), null, 'pastor não é de um setor só');
  select count(*) into v_all from public.people;
  perform tests.login('pr2@p.test', 'aal1');
  perform tests.eq((select count(*) from public.people), v_all, 'pastor vê todas as pessoas');
  perform tests.eq(app.leads_sector(s_louvor) and app.leads_sector(s_midia) and app.leads_ark(a_pao) and app.leads_ark(a_sinai) and app.manages_visitors(v_org), true, 'pastor cuida de setores, arcas e visitantes');
  perform tests.eq(public.save_person(v_org, null, 'Nova Ovelha', null, null, null, 'membro', null, null, true) is not null, true, 'pastor cadastra pessoa sem grupo');
  perform tests.eq((select count(*) from public.financial_accounts) + (select count(*) from public.memberships) + (select count(*) from public.audit_log), 0::bigint, 'pastor não vê o financeiro nem a auditoria');
  perform tests.throws(format('select public.grant_access(%L,%L,%L,null,%L)', v_org, tests.user_id('pr2@p.test'), 'x', 'supervisor_arcas'), 'permissão', 'pastor não cria usuários');
  perform tests.throws(format('select public.invite_member(%L,%L,%L)', v_org, 'x@p.test', 'operador'), 'permissão', 'pastor não convida para o financeiro');
  perform tests.login('pastor@p.test');
  perform public.revoke_access((select id from public.access_grants where user_id = tests.user_id('pr2@p.test')));
  perform tests.login('pr2@p.test');
  perform tests.eq((select count(*) from public.people), 1::bigint, 'pastor sem acesso vê só a si mesmo');

  -- revogar
  perform tests.login('pastor@p.test');
  perform tests.eq((select new_data ? 'phone' or new_data ? 'full_name' from public.audit_log where table_name = 'people' limit 1), false, 'auditoria sem dados pessoais');
  select id into g from public.access_grants where user_id = tests.user_id('louvor@p.test');
  perform public.revoke_access(g);
  perform tests.login('louvor@p.test');
  perform tests.eq((select count(*) from public.people), 1::bigint, 'acesso retirado: vê só a si mesmo');
  perform tests.eq((select count(*) from public.sectors), 0::bigint, 'acesso retirado: sai do sistema');
end $$;
rollback;
