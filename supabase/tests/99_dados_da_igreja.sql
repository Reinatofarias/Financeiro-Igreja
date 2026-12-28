-- Dados da igreja: só o administrador muda, e só com valores válidos.
begin;
do $$
declare v_org uuid; n int; sc uuid;
begin
  perform tests.new_user(x) from unnest(array['p@di.test','l@di.test']) x;
  perform tests.login('p@di.test');
  v_org := public.create_organization('Dados Teste');
  select id into sc from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('l@di.test'), 'Lu', null, 'lider_setor', sc, null);
  update public.organizations set phone = '81999990000', address = 'Rua Um, 10', brand_color = '#113355', messages = '{"kids_chamar":"Oi, {nome}"}' where id = v_org;
  perform tests.eq((select brand_color || ':' || (messages ->> 'kids_chamar') from public.organizations where id = v_org), '#113355:Oi, {nome}', 'administrador muda');
  perform tests.throws(format('update public.organizations set brand_color = ''red'' where id = %L', v_org), 'check', 'cor inválida');
  perform tests.throws(format('update public.organizations set messages = ''[]'' where id = %L', v_org), 'check', 'mensagens inválidas');
  perform tests.login('l@di.test');
  update public.organizations set brand_color = '#000000' where id = v_org;
  get diagnostics n = row_count;
  perform tests.eq(n, 0, 'líder não muda');
end $$;
rollback;
