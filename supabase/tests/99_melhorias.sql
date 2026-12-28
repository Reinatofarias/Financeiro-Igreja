-- Planilha de pessoas, relatório do mês, aviso de erro, troca de escala, validade dos documentos, resumo do extrato e busca.
begin;
do $$
declare
  v_org uuid; v_other uuid; sl uuid; sk uuid; k1 uuid; f uuid; r1 uuid; a1 uuid; t1 uuid; p_ana uuid; p_beto uuid; p_caio uuid; p_out uuid;
  v_list jsonb; d date; j jsonb; e1 uuid; acc uuid; s_out uuid;
begin
  perform tests.new_user(x) from unnest(array['p@m.test','lider@m.test','past@m.test','op@m.test','fora@m.test']) x;
  perform tests.login('fora@m.test'); v_other := public.create_organization('Outra M');
  select id into s_out from public.sectors where organization_id = v_other limit 1;
  perform tests.login('p@m.test'); v_org := public.create_organization('Melhorias Teste');
  d := app.org_today(v_org);
  select id into sl from public.sectors where slug = 'adorai' and organization_id = v_org;
  select id into sk from public.sectors where slug = 'midia' and organization_id = v_org;
  select id into k1 from public.arks where organization_id = v_org order by sort limit 1;
  select id into f from public.duty_roles where sector_id = sl and name = 'Vocal';
  perform public.grant_access(v_org, tests.user_id('lider@m.test'), 'Lia Líder', null, 'lider_setor', sl, null);
  perform public.grant_access(v_org, tests.user_id('past@m.test'), 'Paulo Pastor', null, 'pastor', null, null);
  perform public.invite_member(v_org, 'op@m.test', 'operador');

  -- ---------------------------------------------------------------- planilha
  perform public.save_person(v_org, null, 'José da Silva', '81988880001', 'jose@x.test', null, 'membro', null, null, true);
  v_list := jsonb_build_array(
    jsonb_build_object('name', 'Ana Souza', 'phone', '(81) 98888-1234', 'sector', sl, 'ark', k1, 'birth', '1990-05-10'),
    jsonb_build_object('name', 'JOSE DA SILVA'),
    jsonb_build_object('name', 'José S.', 'phone', '5581988880001'),
    jsonb_build_object('name', 'Maria da Silva', 'phone', '81988880001'),
    jsonb_build_object('name', 'ana souza'),
    jsonb_build_object('name', 'Beto Lima', 'phone', '123'),
    jsonb_build_object('name', 'Criança', 'birth', (d - 1000)::text),
    jsonb_build_object('name', 'Rui', 'birth', '1990-02-31'),
    jsonb_build_object('name', 'Lu', 'kind', 'pastor'),
    jsonb_build_object('name', ''),
    jsonb_build_object('name', 'Zé Intruso', 'sector', s_out));
  perform tests.login('lider@m.test');
  perform tests.throws(format('select * from public.import_people(%L,%L,true,true)', v_org, v_list), 'Só administradores', 'líder não importa a planilha');
  perform tests.login('fora@m.test');
  perform tests.throws(format('select * from public.import_people(%L,%L,true,true)', v_org, v_list), 'Só administradores', 'outra igreja não importa');
  perform tests.login('past@m.test');
  perform tests.eq((select string_agg(status, ',' order by line) from public.import_people(v_org, v_list, false, false)),
    'nova,repetida,repetida,nova,repetida,problema,problema,problema,problema,problema,problema', 'confere cada linha antes de salvar');
  perform tests.eq((select count(*) from public.people where organization_id = v_org and full_name = 'Ana Souza'), 0::bigint, 'conferir não salva ninguém');
  perform tests.throws(format('select * from public.import_people(%L,%L,false,true)', v_org, v_list), 'autorizaram', 'sem autorização não salva');
  perform tests.eq((select count(*) from public.import_people(v_org, v_list, true, true) where status = 'nova'), 2::bigint, 'salva só as novas');
  perform tests.eq((select count(*) from public.import_people(v_org, v_list, true, true) where status = 'nova'), 0::bigint, 'importar de novo não repete ninguém');
  select id into p_ana from public.people where organization_id = v_org and full_name = 'Ana Souza';
  perform tests.eq((select phone from public.people where id = p_ana), '81988881234', 'guarda só os números do telefone');
  perform tests.eq((select count(*) from public.sector_people where person_id = p_ana and sector_id = sl) + (select count(*) from public.ark_people where person_id = p_ana and ark_id = k1), 2::bigint, 'entra no setor e na arca');

  -- ---------------------------------------------------------------- troca de escala
  p_beto := public.save_person(v_org, null, 'Beto Carlos Lima', null, null, null, 'membro', null, null, true, true, sl);
  p_caio := public.save_person(v_org, null, 'Caio Reis', null, null, null, 'membro', null, null, true, true, sl);
  p_out := public.save_person(v_org, null, 'Duda Fora', null, null, null, 'membro', null, null, true, true, sk);
  r1 := public.create_roster(sl, 'Culto de Domingo', d + 5, '18:00', null);
  a1 := public.assign_roster(r1, f, p_ana);
  select token into t1 from public.roster_people where id = a1;
  perform tests.login_anon();
  perform tests.throws(format('select public.roster_swap(%L)', t1), 'denied', 'só o servidor lê quem pode trocar');
  perform tests.logout();
  perform tests.eq(public.roster_swap(t1), null::jsonb, 'a lista só abre para quem não pode ir');
  perform public.answer_roster(t1, false, null);
  insert into public.people_unavailable (organization_id, person_id, on_date) values (v_org, p_caio, d + 5);
  j := public.roster_swap(t1);
  perform tests.eq(j -> 'people' -> 0 ->> 'name', 'Beto Lima', 'mostra primeiro e último nome');
  perform tests.eq((select string_agg(x ->> 'name', ',') from jsonb_array_elements(j -> 'people') x) like '%Caio%', false, 'quem avisou que não pode não aparece');
  perform tests.throws(format('select public.suggest_substitute(%L,%L)', t1, p_out), 'não está mais disponível', 'só indica gente do setor');
  perform public.suggest_substitute(t1, p_beto);
  perform tests.eq(public.roster_swap(t1) ->> 'suggested', 'Beto Lima', 'guarda a indicação');
  perform tests.login('fora@m.test');
  perform tests.throws(format('select public.approve_substitute(%L)', a1), 'não cuida', 'outro não aprova a troca');
  perform tests.login('lider@m.test');
  perform public.approve_substitute(a1);
  perform tests.eq((select status from public.roster_people where roster_id = r1 and person_id = p_beto), 'pendente', 'a pessoa indicada entra na escala');
  perform tests.throws(format('select public.approve_substitute(%L)', a1), 'não está mais aberta', 'não aprova duas vezes');

  -- ---------------------------------------------------------------- relatório do mês
  perform tests.throws(format('select public.pastor_report(%L,%L)', v_org, d), 'Só administradores', 'líder não vê o relatório');
  perform tests.login('past@m.test');
  perform public.save_person(v_org, null, 'Vera Visita', '81977770000', null, null, 'visitante', null, null, true);
  perform public.save_ark_meeting(k1, null, d, 'Fé', null, 2, array[p_ana], '[]', true);
  j := public.pastor_report(v_org, d);
  perform tests.eq(j -> 'now' ->> 'visitors', '1', 'conta os visitantes do mês');
  perform tests.eq((j -> 'now' ->> 'meetings') || ':' || (j -> 'now' ->> 'presence') || ':' || (j -> 'now' ->> 'ark_visitors'), '1:1:2', 'conta encontros, presença e visitantes das arcas');
  perform tests.eq(j -> 'before' ->> 'visitors', '0', 'traz o mês anterior');
  perform tests.eq((select x ->> 'presence' from jsonb_array_elements(j -> 'arks') x limit 1), '1', 'mostra cada arca');

  -- ---------------------------------------------------------------- busca
  perform tests.eq((select count(*) from public.search_all(v_org, 'jose silva') where kind = 'pessoa'), 1::bigint, 'acha sem acento e com nome do meio');
  perform tests.eq((select count(*) from public.search_all(v_org, '98888-1234') where kind = 'pessoa'), 1::bigint, 'acha pelo telefone');
  perform tests.eq((select count(*) from public.search_all(v_org, 'domingo') where kind = 'escala'), 1::bigint, 'acha a escala');
  perform tests.eq((select count(*) from public.search_all(v_org, 'a')), 0::bigint, 'pede ao menos duas letras');
  perform tests.eq((select count(*) from public.search_all(v_org, '%%')), 0::bigint, 'símbolo não vira curinga');
  perform tests.login('lider@m.test');
  perform tests.eq((select count(*) from public.search_all(v_org, 'duda')), 0::bigint, 'líder não acha quem não é do setor dele');
  perform tests.eq((select string_agg(ref, ',') from public.search_all(v_org, 'midia')), null::text, 'líder não acha setor dos outros');
  perform tests.login('fora@m.test');
  perform tests.eq((select count(*) from public.search_all(v_org, 'ana')), 0::bigint, 'outra igreja não acha ninguém');

  -- ---------------------------------------------------------------- resumo do extrato
  perform tests.login('p@m.test');
  acc := public.create_financial_account(v_org, 'Banco M', 'banco', 'cora', '2020-01-01', 0);
  perform tests.eq((select count(*) from public.statement_months(acc)), 0::bigint, 'sem extrato não há resumo');
  perform public.import_statement(v_org, acc, 'csv', 'a.csv', repeat('b', 64),
    '[{"external_id":"1","posted_date":"2020-02-10","net_cents":1000},{"external_id":"2","posted_date":"2020-03-02","net_cents":5000},{"external_id":"3","posted_date":"2020-03-05","net_cents":-1500}]', null, null);
  perform tests.eq((select string_agg(month || ':' || income_cents || ':' || expense_cents || ':' || pending, ' ' order by month) from public.statement_months(acc)),
    '2020-02-01:1000:0:1 2020-03-01:5000:1500:2', 'resume o último mês e o anterior');
  perform tests.login('past@m.test');
  perform tests.eq((select count(*) from public.statement_months(acc)), 0::bigint, 'quem não é do financeiro não vê o extrato');

  -- ---------------------------------------------------------------- validade do documento
  perform tests.logout();
  insert into public.events (organization_id, slug, title, starts_at, status) values (v_org, 'velho', 'Velho', now() - interval '40 days', 'publicado') returning id into e1;
  insert into public.event_registrations (organization_id, event_id, full_name, phone, document_type, document) values (v_org, e1, 'Ana Souza', '81988881234', 'rg', '12345');
  insert into public.events (organization_id, slug, title, starts_at, status) values (v_org, 'novo', 'Novo', now() - interval '20 days', 'publicado') returning id into e1;
  insert into public.event_registrations (organization_id, event_id, full_name, phone, document_type, document) values (v_org, e1, 'Ana Souza', '81988881234', 'rg', '12345');
  perform tests.eq(public.expire_event_documents(), 1, 'apaga só o documento de evento passado há mais de 30 dias');
  perform tests.eq((select count(*) from public.event_registrations where organization_id = v_org), 2::bigint, 'a inscrição continua');

  -- ---------------------------------------------------------------- aviso de erro (vale para a primeira igreja do sistema)
  declare v_first uuid; v_admin uuid; begin
    select id into v_first from public.organizations order by created_at limit 1;
    select user_id into v_admin from public.memberships where organization_id = v_first and role = 'admin' and is_active limit 1;
    insert into public.push_devices (user_id, endpoint, p256dh, auth) values (v_admin, 'https://fcm.googleapis.com/fcm/send/erro', repeat('a', 87), repeat('b', 22));
    perform tests.eq((select count(*) from public.report_error('/360/painel', 'TypeError') where endpoint = 'https://fcm.googleapis.com/fcm/send/erro'), 1::bigint, 'o erro avisa o administrador');
    perform tests.eq((select count(*) from public.report_error('/360/painel', 'TypeError')) + (select count(*) from public.report_error('/360/kids', 'Error')), 0::bigint, 'um aviso só a cada seis horas');
    perform tests.eq((select times from public.system_errors where organization_id = v_first and place = '/360/painel'), 2, 'conta quantas vezes aconteceu');
  end;
  perform tests.login('past@m.test');
  perform tests.throws(format('select public.resolve_errors(%L)', v_org), 'permissão', 'só o administrador dá baixa nos erros');
  perform tests.eq((select count(*) from public.system_errors), 0::bigint, 'só o administrador vê os erros');
  perform tests.throws('select * from public.report_error(''x'',''y'')', 'denied', 'só o servidor registra erro');
end $$;
rollback;
