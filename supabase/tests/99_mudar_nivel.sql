-- Mudar nível: o acesso antigo sai e o novo entra, só pela mão do administrador, e nunca sobre si mesmo.
begin;
do $$
declare v_org uuid; s1 uuid; s2 uuid; a1 uuid; lia uuid; teo uuid; g uuid;
begin
  perform tests.new_user(x) from unnest(array['p@n.test','lia@n.test','teo@n.test','novo@n.test','fora@n.test']) x;
  perform tests.login('fora@n.test');
  perform public.create_organization('Outra Igreja');
  perform tests.login('p@n.test');
  v_org := public.create_organization('Nível Teste');
  lia := tests.user_id('lia@n.test'); teo := tests.user_id('teo@n.test');
  select id into s1 from public.sectors where organization_id = v_org order by sort limit 1;
  select id into s2 from public.sectors where organization_id = v_org order by sort offset 1 limit 1;
  select id into a1 from public.arks where organization_id = v_org order by sort limit 1;
  g := public.grant_access(v_org, lia, 'Lia', null, 'lider_setor', s1, null);
  perform public.invite_member(v_org, 'teo@n.test', 'operador');

  -- quem não administra não muda nada
  perform tests.login('lia@n.test');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, teo, null, 'admin'), 'permissão', 'líder não muda nível');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, lia, g, 'admin'), 'permissão', 'líder não se promove');
  perform tests.login('fora@n.test');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, lia, g, 'pastor'), 'permissão', 'administrador de outra igreja não muda nível');
  perform tests.login('p@n.test', 'aal1');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, lia, g, 'pastor'), 'MFA', 'mudar nível exige as duas etapas do administrador');
  perform tests.login('p@n.test');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, tests.user_id('p@n.test'), null, 'pastor'), 'próprio nível', 'não muda o próprio nível');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, tests.user_id('novo@n.test'), null, 'admin'), 'não existe mais', 'quem não tem acesso não é promovido por aqui');

  -- líder de setor vira líder de arca
  perform public.change_access(v_org, lia, g, 'lider_arca', null, a1);
  perform tests.eq((select string_agg(level, ',') from public.access_grants where user_id = lia and revoked_at is null), 'lider_arca', 'só o nível novo fica');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, lia, g, 'pastor'), 'não existe mais', 'acesso já trocado não vale de novo');

  -- troca que falha não tira o acesso atual
  select id into g from public.access_grants where user_id = lia and revoked_at is null;
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, lia, g, 'lider_setor'), null, 'líder de setor sem setor é recusado');
  perform tests.eq((select count(*) from public.access_grants where id = g and revoked_at is null), 1::bigint, 'o acesso atual continua quando a troca falha');

  -- promovida a administradora, mantendo a arca
  perform public.change_access(v_org, lia, g, 'admin', null, null, false, true);
  perform tests.eq((select role::text from public.memberships where user_id = lia and is_active), 'admin', 'virou administradora');
  perform tests.eq((select count(*) from public.access_grants where user_id = lia and revoked_at is null), 1::bigint, 'e manteve a arca');

  -- convite aberto não traz o perfil antigo de volta
  perform public.change_access(v_org, teo, null, 'aprovador');
  perform tests.login('teo@n.test'); perform public.accept_my_invitations();
  perform tests.login('p@n.test');
  perform tests.eq((select role::text from public.memberships where user_id = teo and is_active), 'aprovador', 'convite antigo não desfaz a troca');
  perform tests.throws(format('select public.change_access(%L,%L,%L,%L)', v_org, teo, null, 'aprovador'), 'já tem este nível', 'mesmo nível é recusado');

  -- do financeiro para auxiliar de um setor
  perform public.change_access(v_org, teo, null, 'lider_setor', s2, null, true);
  perform tests.eq((select count(*) from public.memberships where user_id = teo and is_active), 0::bigint, 'saiu do financeiro');
  perform tests.eq((select is_helper from public.access_grants where user_id = teo and revoked_at is null), true, 'entrou como auxiliar');

  -- administradora volta a ser pastora
  perform public.change_access(v_org, lia, null, 'pastor');
  perform tests.eq((select count(*) from public.memberships where organization_id = v_org and role = 'admin' and is_active), 1::bigint, 'sobra quem pediu a troca');
end $$;
rollback;
