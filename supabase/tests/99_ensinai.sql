-- Ensinai: quem ensina cuida dos cursos; o aluno entra pelo link e vê só as próprias notas.
begin;
do $$
declare v_org uuid; se uuid; sl uuid; c uuid; c2 uuid; l1 uuid; l2 uuid; l3 uuid; a uuid; ta uuid; tb uuid; ana uuid; bia uuid; j jsonb; d date;
begin
  perform tests.new_user(x) from unnest(array['pastor@e.test','ensino@e.test','louvor@e.test']) x;
  perform tests.login('pastor@e.test');
  v_org := public.create_organization('Ensinai Teste');
  d := app.org_today(v_org);
  select id into se from public.sectors where organization_id = v_org and slug = 'ensinai';
  select id into sl from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('ensino@e.test'), 'Edu Ensino', null, 'lider_setor', se, null);
  perform public.grant_access(v_org, tests.user_id('louvor@e.test'), 'Lu Louvor', null, 'lider_setor', sl, null);
  -- as páginas do site mostram a primeira igreja
  reset role;
  update public.organizations set created_at = '2000-01-01' where id = v_org;

  perform tests.login('ensino@e.test');
  c := public.save_course(null, v_org, ' Rota  Proclamai ', 'Primeiros passos', 'Pr. Teste', true, false);
  perform tests.eq((select slug from public.courses where id = c), 'rota-proclamai', 'endereço do curso');
  perform tests.throws(format('select public.publish_course(%L,true)', c), 'pelo menos uma aula', 'não publica vazio');
  perform tests.throws(format('select public.save_lesson(null,%L,%L,null,null,null,null)', c, 'Vazia'), 'vídeo', 'aula sem conteúdo');
  l1 := public.save_lesson(null, c, 'Aula 1', 'Texto', 'dQw4w9WgXcQ', null, null);
  l2 := public.save_lesson(null, c, 'Aula 2', null, 'dQw4w9WgXcQ', 'https://exemplo.com/a.pdf', null);
  l3 := public.save_lesson(null, c, 'Aula 3', 'Segredo futuro', null, null, d + 7);
  perform tests.throws(format('select public.save_lesson(null,%L,%L,null,null,%L,null)', c, 'Link ruim', 'javascript:alert(1)'), null, 'só link https');
  perform public.move_lesson(l2, true);
  perform tests.eq((select string_agg(title, ',' order by position) from public.lessons where course_id = c), 'Aula 2,Aula 1,Aula 3', 'reordena');
  perform public.move_lesson(l2, true);
  perform tests.eq((select position from public.lessons where id = l2), 1, 'a primeira não sobe');

  reset role;
  perform tests.eq(public.course_by_slug('rota-proclamai'), null::jsonb, 'fora do site até publicar');
  perform tests.throws($q$select public.enroll_in_course('rota-proclamai','Ana Souza','81999990000',true)$q$, 'encerradas', 'nem inscreve');
  perform tests.login('ensino@e.test');
  perform public.publish_course(c, true);

  reset role;
  j := public.course_by_slug('rota-proclamai');
  perform tests.eq(jsonb_array_length(j -> 'list'), 3, 'mostra o programa');
  perform tests.eq(j::text ~ 'dQw4|exemplo|Segredo', false, 'sem o conteúdo para quem não é aluno');
  perform tests.throws($q$select public.enroll_in_course('rota-proclamai','Ana Souza','81999990000',false)$q$, 'autorização', 'exige autorização');
  ta := public.enroll_in_course('rota-proclamai', 'Ana Souza', '(81) 99999-0000', true);
  tb := public.enroll_in_course('rota-proclamai', 'Bia Lima', '81999990001', true);
  perform tests.eq(ta is not null and tb is not null, true, 'aluno novo recebe o link');
  perform tests.eq(public.enroll_in_course('rota-proclamai', 'ANA', '81999990000', true), null::uuid, 'quem já é aluno não recebe o link de novo');
  select id into ana from public.students where token = ta;
  select id into bia from public.students where token = tb;
  j := public.student_portal(ta);
  perform tests.eq(j::text ~ 'dQw4', true, 'aluno recebe o vídeo');
  perform tests.eq(j::text ~ 'Segredo', false, 'aula futura fica fechada');
  perform tests.eq(public.student_portal(gen_random_uuid()), null::jsonb, 'link inventado não abre');
  perform public.mark_lesson(ta, l1, true);
  perform public.mark_lesson(ta, l1, true);
  perform tests.eq((select count(*) from public.lesson_views), 1::bigint, 'marca uma vez');
  perform tests.throws(format('select public.mark_lesson(%L,%L,true)', ta, l3), 'não está liberada', 'não marca aula futura');

  perform tests.login('ensino@e.test');
  a := public.save_assessment(null, c, 'Prova 1', 10);
  perform tests.throws(format('select public.save_grades(%L,%L)', a, jsonb_build_array(jsonb_build_object('student', ana, 'grade', 11))), 'de 0 a 10', 'nota acima do máximo');
  perform public.save_grades(a, jsonb_build_array(jsonb_build_object('student', ana, 'grade', 8.5), jsonb_build_object('student', bia, 'grade', 6)));
  perform tests.throws(format('select public.save_grades(%L,%L)', a, jsonb_build_array(jsonb_build_object('student', gen_random_uuid(), 'grade', 1))), 'não está neste curso', 'nota só de aluno do curso');
  perform tests.throws(format('select public.save_assessment(%L,null,%L,8)', a, 'Prova 1'), 'maiores', 'máximo não fica abaixo das notas');
  c2 := public.save_course(null, v_org, 'Rota Proclamai', null, null, true, true);
  perform tests.eq((select slug from public.courses where id = c2), 'rota-proclamai-2', 'endereço não repete');
  perform public.save_lesson(null, c2, 'Aberta', null, 'dQw4w9WgXcQ', null, null);
  perform public.publish_course(c2, true);
  perform tests.throws('select public.student_portal(gen_random_uuid())', 'denied', 'portal só pelo servidor');

  reset role;
  j := public.student_portal(ta);
  perform tests.eq((j #>> '{courses,0,grades,0,grade}')::numeric, 8.5, 'aluno vê a própria nota');
  perform tests.eq(jsonb_array_length(j -> 'others'), 1, 'vê o outro curso aberto');
  perform tests.eq(public.course_by_slug('rota-proclamai-2')::text ~ 'dQw4', true, 'curso aberto mostra a aula a todos');
  perform public.student_enroll(ta, 'rota-proclamai-2');
  perform tests.eq(jsonb_array_length(public.student_portal(ta) -> 'courses'), 2, 'entra em outro curso');

  perform tests.login('louvor@e.test');
  perform tests.eq((select count(*) from public.courses) + (select count(*) from public.students) + (select count(*) from public.grades) + (select count(*) from public.lesson_views), 0::bigint, 'outro setor não vê');
  perform tests.throws(format('select public.save_lesson(null,%L,%L,%L,null,null,null)', c, 'X1', 'x'), 'não cuida', 'nem mexe');
  perform tests.throws(format('select public.save_grades(%L,%L)', a, '[]'), 'não cuida', 'nem dá nota');

  perform tests.login('pastor@e.test');
  perform tests.throws(format('select public.delete_course(%L)', c), 'tem alunos', 'não apaga curso com aluno');
  perform public.renew_student_link(bia);
  perform public.save_grades(a, jsonb_build_array(jsonb_build_object('student', bia, 'grade', null)));
  perform tests.eq((select count(*) from public.grades where student_id = bia), 0::bigint, 'nota em branco apaga');
  perform public.remove_student(c, ana);
  perform tests.eq((select count(*) from public.students where id = ana), 1::bigint, 'continua aluno do outro curso');
  perform tests.eq((select count(*) from public.grades where student_id = ana) + (select count(*) from public.lesson_views where student_id = ana), 0::bigint, 'saíram as notas do curso');
  perform public.remove_student(c2, ana);
  perform tests.eq((select count(*) from public.students where id = ana), 0::bigint, 'sem curso, o cadastro some');
  perform tests.eq((select count(*) from public.audit_log where table_name = 'students' and (coalesce(old_data::text, '') || coalesce(new_data::text, '')) ~ 'Souza|Lima|8199|token'), 0::bigint, 'auditoria sem dados do aluno');
  reset role;
  perform tests.eq(public.student_portal(tb), null::jsonb, 'link antigo parou');
end $$;
rollback;
