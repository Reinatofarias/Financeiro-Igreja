-- Configurações: só quem administra mexe em arcas e setores, e o endereço não muda ao renomear.
begin;
do $$
declare v_org uuid; a uuid; a2 uuid; s uuid; kids uuid; g uuid;
begin
  perform tests.new_user(x) from unnest(array['pastor@cf.test','lia@cf.test','outra@cf.test']) x;
  perform tests.login('outra@cf.test');
  g := public.create_organization('Outra Igreja Teste');
  perform tests.login('pastor@cf.test');
  v_org := public.create_organization('Configurações Teste');
  a := public.save_group(v_org, 'arca', null, 'Água Viva & Pão', null, '#123abc', false);
  perform tests.eq((select slug from public.arks where id = a), 'agua-viva-pao', 'endereço a partir do nome');
  perform public.save_group(v_org, 'arca', a, 'Rio de Vida', null, '#123abc', false);
  perform tests.eq((select slug || ' ' || name from public.arks where id = a), 'agua-viva-pao Rio de Vida', 'renomear mantém o endereço');
  a2 := public.save_group(v_org, 'arca', null, 'Água Viva Pão', null, '#123abc', false);
  perform tests.eq((select slug from public.arks where id = a2), 'agua-viva-pao-2', 'endereço repetido ganha número');
  perform tests.throws(format('select public.save_group(%L,%L,null,%L,null,%L)', v_org, 'arca', 'rio de vida', '#123abc'), 'Já existe', 'nome repetido');
  perform tests.throws(format('select public.save_group(%L,%L,null,%L,null,%L)', v_org, 'arca', 'Nova', 'red'), 'cor', 'cor inválida');
  perform tests.throws(format('select public.save_group(%L,%L,%L,%L,null)', g, 'setor', null, 'Invasor'), 'permiss', 'não mexe em outra igreja');
  s := public.save_group(v_org, 'setor', null, 'Recepção', 'Quem recebe na porta.', null, false);
  select id into kids from public.sectors where organization_id = v_org and slug = 'kids';
  perform public.save_group(v_org, 'setor', kids, 'Infantil', null);
  perform tests.eq((select slug from public.sectors where id = kids), 'kids', 'o Kids continua funcionando com outro nome');
  perform public.grant_access(v_org, tests.user_id('lia@cf.test'), 'Lia Porta', null, 'lider_setor', s, null);
  perform tests.throws(format('select public.set_group_active(%L,%L,%L,false)', v_org, 'setor', s), 'líder', 'não desativa com líder');
  perform tests.login('lia@cf.test');
  perform tests.throws(format('select public.save_group(%L,%L,%L,%L,null)', v_org, 'setor', s, 'Porta'), 'permiss', 'líder não renomeia');
  perform tests.throws(format('select public.set_group_active(%L,%L,%L,false)', v_org, 'arca', a), 'permiss', 'líder não desativa');
  perform tests.login('pastor@cf.test');
  select id into g from public.access_grants where sector_id = s;
  perform public.revoke_access(g);
  perform public.set_group_active(v_org, 'setor', s, false);
  perform tests.eq((select is_active from public.sectors where id = s), false, 'desativado');
  perform public.set_group_active(v_org, 'setor', s, true);
  perform tests.eq((select is_active from public.sectors where id = s), true, 'reativado');
  perform tests.throws(format('select public.set_group_active(%L,%L,%L,false)', v_org, 'outro', a), 'não encontrado', 'tipo inválido');
end $$;
rollback;
