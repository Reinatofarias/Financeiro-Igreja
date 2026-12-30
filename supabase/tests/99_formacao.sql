-- Ensinai: formação com disciplinas, arquivos, perguntas, média, situação e ligação com o cadastro de pessoas.
begin;
do $$
declare v_org uuid; se uuid; sl uuid; g uuid; d1 uuid; d2 uuid; d3 uuid; av uuid; l1 uuid; l2 uuid; l3 uuid; a1 uuid; a2 uuid; f uuid; ta uuid; tb uuid; ana uuid; bia uuid; pa uuid; j jsonb; v_path text;
begin
  perform tests.new_user(x) from unnest(array['pastor@e.test','ensino@e.test','louvor@e.test']) x;
  perform tests.login('pastor@e.test');
  v_org := public.create_organization('Ensinai Teste');
  select id into se from public.sectors where organization_id = v_org and slug = 'ensinai';
  select id into sl from public.sectors where organization_id = v_org and slug = 'adorai';
  perform public.grant_access(v_org, tests.user_id('ensino@e.test'), 'Edu Ensino', null, 'lider_setor', se, null);
  perform public.grant_access(v_org, tests.user_id('louvor@e.test'), 'Lu Louvor', null, 'lider_setor', sl, null);
  pa := public.save_person(v_org, null, 'Ana Souza', '5581999990000', null, null, 'membro', null, null, true, true, null, null);
  reset role;
  update public.organizations set created_at = '2000-01-01' where id = v_org;

  perform tests.login('ensino@e.test');
  g := public.save_program(null, v_org, 'Rota Proclamai', 'Formação', true);
  d1 := public.save_course(null, v_org, 'Fundamentos', null, 'Pr. Um', true, false, g, 7, false);
  d2 := public.save_course(null, v_org, 'Liderança', null, 'Pr. Dois', true, false, g, 7, false);
  av := public.save_course(null, v_org, 'Avulso', null, null, true, false);
  perform tests.throws(format('select public.save_course(null,%L,%L,null,null,true,false,null,11)', v_org, 'Nota ruim'), 'de 0 a 10', 'média mínima até 10');
  perform public.move_discipline(d2, true);
  perform tests.eq((select string_agg(title, ',' order by program_position) from public.courses where program_id = g), 'Liderança,Fundamentos', 'reordena disciplinas');
  perform public.move_discipline(d2, false);
  perform tests.throws(format('select public.publish_program(%L,true)', g), 'uma disciplina', 'formação vazia não publica');
  l1 := public.save_lesson(null, d1, 'Aula 1', 'Texto', null, null, null);
  l2 := public.save_lesson(null, d2, 'Aula 2', null, 'dQw4w9WgXcQ', null, null);
  l3 := public.save_lesson(null, d1, 'Futura', 'Texto', null, null, app.org_today(v_org) + 9);
  perform public.publish_course(d1, true); perform public.publish_course(d2, true);
  perform public.publish_program(g, true);

  -- arquivos
  v_path := v_org || '/' || l1 || '/a.pdf';
  perform tests.throws(format('select public.add_lesson_file(%L,%L,%L)', l1, v_path, 'Apostila.pdf'), 'não chegou', 'só registra o que foi enviado');
  insert into storage.objects (bucket_id, name) values ('aulas', v_path), ('aulas', v_org || '/' || l3 || '/b.mp3'), ('aulas', v_org || '/' || l1 || '/c.exe');
  f := public.add_lesson_file(l1, v_path, ' Apostila.pdf ');
  perform tests.throws(format('select public.add_lesson_file(%L,%L,%L)', l1, v_org || '/' || l1 || '/c.exe', 'c.exe'), 'PDF ou um áudio', 'só PDF e áudio');
  perform tests.throws(format('select public.add_lesson_file(%L,%L,%L)', l2, v_path, 'x'), 'não chegou', 'arquivo é da aula dele');
  perform public.add_lesson_file(l3, v_org || '/' || l3 || '/b.mp3', 'Áudio');
  perform tests.eq((select kind from public.lesson_files where lesson_id = l3), 'audio', 'áudio');

  reset role;
  j := public.public_courses();
  perform tests.eq(jsonb_array_length(j), 1, 'no site, só a formação publicada');
  perform tests.eq((j #>> '{0,disciplines}')::integer, 2, 'com duas disciplinas');
  perform tests.eq(jsonb_array_length(public.program_by_slug('rota-proclamai') -> 'list'), 2, 'página da formação');
  perform tests.throws($q$select public.enroll_in_course('fundamentos','Ana','81999990000',true)$q$, 'formação', 'não se inscreve só na disciplina');
  ta := public.enroll_in_program('rota-proclamai', 'Ana Souza', '(81) 99999-0000', true);
  tb := public.enroll_in_program('rota-proclamai', 'Bia Lima', '81988887777', true);
  perform tests.eq(public.enroll_in_program('rota-proclamai', 'Ana', '81999990000', true), null::uuid, 'link não sai de novo');
  select id into ana from public.students where token = ta;
  select id into bia from public.students where token = tb;
  perform tests.eq((select person_id from public.students where id = ana), pa, 'aluna ligada ao cadastro, com ou sem o 55');
  perform tests.eq((select person_id from public.students where id = bia), null::uuid, 'aluna de fora');
  j := public.student_portal(ta);
  perform tests.eq(jsonb_array_length(j -> 'courses'), 2, 'entrou nas duas disciplinas');
  perform tests.eq(j #>> '{courses,0,title}', 'Fundamentos', 'na ordem da formação');
  perform tests.eq((select name from public.student_file(ta, f)), 'Apostila.pdf', 'aluno baixa');
  perform tests.eq((select count(*) from public.student_file(gen_random_uuid(), f)), 0::bigint, 'link inventado não baixa');
  perform tests.eq((select count(*) from public.student_file(ta, (select id from public.lesson_files where lesson_id = l3))), 0::bigint, 'nem aula futura');
  perform tests.eq((select count(*) from public.open_file('fundamentos', f)), 0::bigint, 'curso fechado não abre o arquivo');

  -- disciplina nova recebe quem já está na formação
  perform tests.login('ensino@e.test');
  d3 := public.save_course(null, v_org, 'Missões', null, null, true, false, g);
  perform tests.eq((select count(*) from public.course_students where course_id = d3), 2::bigint, 'disciplina nova já tem os alunos');
  perform public.delete_course(d3);
  perform tests.throws(format('select public.remove_student(%L,%L)', d1, ana), 'formação inteira', 'sai pela formação');

  -- perguntas
  reset role;
  perform public.ask_teacher(ta, l1, 'Qual versículo?');
  perform tests.throws(format('select public.ask_teacher(%L,%L,%L)', ta, l3, 'x'), 'não está liberada', 'não pergunta em aula futura');
  perform tests.eq(public.student_portal(tb)::text ~ 'versículo', false, 'colega não vê a pergunta');
  perform tests.login('ensino@e.test');
  perform tests.eq((select count(*) from public.lesson_messages where not from_team and not done), 1::bigint, 'pergunta para responder');
  perform public.answer_student(l1, ana, 'João 3:16');
  perform tests.eq((select count(*) from public.lesson_messages where not from_team and not done), 0::bigint, 'respondida');
  perform tests.throws(format('select public.answer_student(%L,%L,%L)', l1, gen_random_uuid(), 'x'), 'não cuida', 'só aluno do curso');
  reset role;
  j := public.student_portal(ta);
  perform tests.eq((j #>> '{courses,0,list,0,answered}')::boolean, true, 'avisa da resposta nova');
  perform tests.eq(jsonb_array_length(j #> '{courses,0,list,0,chat}'), 2, 'conversa completa');
  perform public.read_answers(tb, l1);
  perform tests.eq((public.student_portal(ta) #>> '{courses,0,list,0,answered}')::boolean, true, 'outro link não marca');
  perform public.read_answers(ta, l1);
  perform tests.eq((public.student_portal(ta) #>> '{courses,0,list,0,answered}')::boolean, false, 'lida');

  -- média e situação
  perform tests.login('ensino@e.test');
  a1 := public.save_assessment(null, d1, 'Prova', 10);
  a2 := public.save_assessment(null, d1, 'Trabalho', 5);
  perform public.save_grades(a1, jsonb_build_array(jsonb_build_object('student', ana, 'grade', 8, 'comment', 'Muito bom'), jsonb_build_object('student', bia, 'grade', 4)));
  perform tests.throws(format('select public.save_grades(%L,%L)', a2, jsonb_build_array(jsonb_build_object('student', ana, 'grade', null, 'comment', 'x'))), 'junto do comentário', 'comentário pede nota');
  perform tests.eq((select average || ' ' || status from public.course_results(d1) where student = ana), '8.0 cursando', 'média parcial');
  perform public.save_course(d1, v_org, 'Fundamentos', null, 'Pr. Um', true, false, g, 7, true);
  perform tests.eq((select status from public.course_results(d1) where student = ana), 'falta_nota', 'encerrada, falta nota');
  perform public.save_grades(a2, jsonb_build_array(jsonb_build_object('student', ana, 'grade', 4.5), jsonb_build_object('student', bia, 'grade', 2)));
  perform tests.eq((select average || ' ' || status from public.course_results(d1) where student = ana), '8.5 aprovado', 'cada avaliação vale o mesmo');
  perform tests.eq((select average || ' ' || status from public.course_results(d1) where student = bia), '4.0 recuperacao', 'abaixo da média');
  perform tests.eq((select distinct final from public.program_results(g) where student = ana), 'cursando', 'formação em andamento');
  perform public.save_course(d2, v_org, 'Liderança', null, null, true, false, g, null, true);
  perform tests.eq((select distinct final from public.program_results(g) where student = ana), 'concluido', 'formação concluída');
  perform tests.eq((select distinct final from public.program_results(g) where student = bia), 'recuperacao', 'formação espera a recuperação');
  reset role;
  perform tests.eq(public.student_portal(ta) #>> '{courses,0,grades,0,comment}', 'Muito bom', 'aluno lê o comentário');
  perform tests.eq(public.student_portal(tb)::text ~ 'Muito bom', false, 'colega não lê');

  -- ficha da pessoa: sem notas
  perform tests.login('pastor@e.test');
  j := public.person_courses(pa);
  perform tests.eq(j #>> '{0,status}', 'aprovado', 'pastor vê a situação');
  perform tests.eq(j::text ~ 'Muito bom|8.5|versículo', false, 'sem notas nem conversa');
  pa := public.save_person(v_org, null, 'Bia Lima', '81988887777', null, null, 'visitante', null, null, true, true, null, null);
  perform tests.eq((select person_id from public.students where id = bia), pa, 'liga quando a pessoa é cadastrada depois');

  perform tests.login('louvor@e.test');
  perform tests.eq((select count(*) from public.programs) + (select count(*) from public.program_students) + (select count(*) from public.lesson_files) + (select count(*) from public.lesson_messages) + (select count(*) from storage.objects), 0::bigint, 'outro setor não vê');
  perform tests.eq(public.person_courses(pa), '[]'::jsonb, 'nem os cursos de quem não acompanha');
  perform tests.throws(format('select * from public.course_results(%L)', d1), 'não cuida', 'nem as médias');
  perform tests.throws(format('insert into storage.objects (bucket_id, name) values (%L,%L)', 'aulas', v_org || '/' || l1 || '/z.pdf'), null, 'nem envia arquivo');
  perform tests.throws(format('select public.link_student(%L,null)', ana), 'não cuida', 'nem liga aluno');
  perform tests.throws(format('select public.ask_teacher(%L,%L,%L)', ta, l1, 'x'), 'denied', 'pergunta só pelo servidor');

  perform tests.login('ensino@e.test');
  perform tests.throws(format('select public.delete_program(%L)', g), 'tem alunos', 'não apaga com alunos');
  perform tests.eq(public.delete_lesson_file(f), v_path, 'devolve o caminho para apagar');
  perform public.link_student(ana, null);
  perform public.remove_program_student(g, ana);
  perform tests.eq((select count(*) from public.students where id = ana), 0::bigint, 'saiu da formação e o cadastro de aluno some');
  perform tests.eq((select count(*) from public.lesson_messages where student_id = ana), 0::bigint, 'com a conversa');
end $$;
rollback;
