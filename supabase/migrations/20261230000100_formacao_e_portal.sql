-- Ensinai: formação com disciplinas (a Rota, por exemplo), PDF e áudio nas aulas, perguntas do aluno com
-- resposta individual, média e situação, e o aluno ligado ao cadastro de pessoas da igreja.
-- Disciplina é um curso que pertence a uma formação. Quem está na formação está em todas as disciplinas dela.

create table public.programs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,70}$'),
  title text not null check (length(title) between 2 and 100),
  description text check (length(description) <= 3000),
  published boolean not null default false,
  enrollment boolean not null default true,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (organization_id, id),
  unique (organization_id, slug)
);

alter table public.courses
  add column program_id uuid,
  add column program_position integer not null default 0,
  add column passing_grade numeric(4, 2) check (passing_grade between 0 and 10),   -- média mínima, de 0 a 10; vazia: sem aprovação por nota
  add column finished boolean not null default false,                              -- encerrado: a situação do aluno passa a ser a final
  add foreign key (organization_id, program_id) references public.programs (organization_id, id) on delete set null (program_id);
create index courses_program_idx on public.courses (program_id, program_position) where program_id is not null;

create table public.program_students (
  program_id uuid not null,
  student_id uuid not null,
  organization_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (program_id, student_id),
  foreign key (organization_id, program_id) references public.programs (organization_id, id) on delete cascade,
  foreign key (organization_id, student_id) references public.students (organization_id, id) on delete cascade
);
create index program_students_student_idx on public.program_students (student_id);

create table public.lesson_files (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  lesson_id uuid not null references public.lessons (id) on delete cascade,
  kind text not null check (kind in ('pdf', 'audio')),
  name text not null check (length(name) between 1 and 160),
  path text not null unique check (path like organization_id::text || '/' || lesson_id::text || '/%'),
  created_at timestamptz not null default now()
);
create index lesson_files_lesson_idx on public.lesson_files (lesson_id, created_at);

-- A conversa de um aluno sobre uma aula. Só ele e a equipe do Ensinai leem.
create table public.lesson_messages (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  lesson_id uuid not null references public.lessons (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  from_team boolean not null,
  body text not null check (length(body) between 1 and 3000),
  done boolean not null default false,          -- do aluno: a equipe já respondeu ou dispensou; da equipe: o aluno já leu
  created_at timestamptz not null default clock_timestamp(),
  created_by uuid references auth.users (id) on delete set null
);
create index lesson_messages_thread_idx on public.lesson_messages (lesson_id, student_id, created_at);
create index lesson_messages_student_idx on public.lesson_messages (student_id, created_at);

alter table public.grades add column comment text check (length(comment) between 1 and 500);
alter table public.students add column person_id uuid references public.people (id) on delete set null;
create index students_person_idx on public.students (person_id) where person_id is not null;

alter table public.programs enable row level security;
alter table public.program_students enable row level security;
alter table public.lesson_files enable row level security;
alter table public.lesson_messages enable row level security;
revoke all on public.programs, public.program_students, public.lesson_files, public.lesson_messages from anon, authenticated;
grant select on public.programs, public.program_students, public.lesson_files, public.lesson_messages to authenticated;
create policy programs_select on public.programs for select to authenticated using (app.teaches(organization_id));
create policy program_students_select on public.program_students for select to authenticated using (app.teaches(organization_id));
create policy lesson_files_select on public.lesson_files for select to authenticated using (app.teaches(organization_id));
create policy lesson_messages_select on public.lesson_messages for select to authenticated using (app.teaches(organization_id));
create trigger audit_programs after insert or update or delete on public.programs for each row execute function app.audit();
create trigger audit_lesson_files after insert or delete on public.lesson_files for each row execute function app.audit();

-- ---------------------------------------------------------------- arquivos das aulas
-- Caminho: {igreja}/{aula}/{arquivo}. O aluno baixa por um endereço que vence, criado pelo servidor.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('aulas', 'aulas', false, 52428800, array['application/pdf', 'audio/mpeg', 'audio/mp4', 'audio/x-m4a', 'audio/aac', 'audio/ogg'])
on conflict (id) do update set public = false;
create policy aulas_select on storage.objects for select to authenticated
  using (bucket_id = 'aulas' and app.teaches(app.try_uuid((storage.foldername(name))[1])));
create policy aulas_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'aulas' and app.teaches(app.try_uuid((storage.foldername(name))[1])));

create function public.add_lesson_file(p_lesson uuid, p_path text, p_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare l public.lessons; v_id uuid; v_kind text := case lower(substring(p_path from '\.([a-zA-Z0-9]+)$')) when 'pdf' then 'pdf' when 'mp3' then 'audio' when 'm4a' then 'audio' when 'aac' then 'audio' when 'ogg' then 'audio' end;
begin
  select * into l from public.lessons where id = p_lesson for update;
  perform app.require_teacher(l.organization_id);
  if v_kind is null then raise exception 'Envie um PDF ou um áudio em MP3, M4A, AAC ou OGG.'; end if;
  if p_path not like l.organization_id::text || '/' || l.id::text || '/%' or not exists (select 1 from storage.objects where bucket_id = 'aulas' and name = p_path) then
    raise exception 'O arquivo não chegou. Envie de novo.';
  end if;
  if (select count(*) from public.lesson_files where lesson_id = l.id) >= 12 then raise exception 'Cada aula aceita até 12 arquivos.'; end if;
  insert into public.lesson_files (organization_id, lesson_id, kind, name, path)
  values (l.organization_id, l.id, v_kind, coalesce(nullif(left(trim(p_name), 160), ''), 'Arquivo'), p_path) returning id into v_id;
  return v_id;
end $$;

-- Devolve o caminho, para o servidor apagar o arquivo guardado.
create function public.delete_lesson_file(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_path text;
begin
  perform app.require_teacher((select organization_id from public.lesson_files where id = p_id));
  delete from public.lesson_files where id = p_id returning path into v_path;
  return v_path;
end $$;

-- ---------------------------------------------------------------- aluno e cadastro de pessoas
-- A pessoa da igreja com o mesmo WhatsApp (8 últimos números) e o mesmo primeiro nome. Com dúvida, não liga.
create function app.person_of_student(p_org uuid, p_name text, p_phone text) returns uuid
language sql stable security definer set search_path = '' as $$
  select case when count(*) = 1 then (array_agg(p.id))[1] end from public.people p
  where p.organization_id = p_org and right(p.phone, 8) = right(p_phone, 8)
    and split_part(app.plain(p.full_name), ' ', 1) = split_part(app.plain(p_name), ' ', 1)
$$;
create function app.link_new_student() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.person_id is null then new.person_id := app.person_of_student(new.organization_id, new.full_name, new.phone); end if;
  return new;
end $$;
create trigger students_link before insert on public.students for each row execute function app.link_new_student();
-- Quem já estudava e só agora entrou no cadastro da igreja.
create function app.link_new_person() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.students s set person_id = new.id
  where s.organization_id = new.organization_id and s.person_id is null and right(s.phone, 8) = right(new.phone, 8)
    and app.person_of_student(s.organization_id, s.full_name, s.phone) = new.id;
  return null;
end $$;
create trigger people_link_student after insert or update of full_name, phone on public.people
  for each row when (new.phone is not null) execute function app.link_new_person();
update public.students s set person_id = app.person_of_student(s.organization_id, s.full_name, s.phone) where s.person_id is null;

create function public.link_student(p_student uuid, p_person uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.students where id = p_student;
  perform app.require_teacher(v_org);
  if p_person is not null and not exists (select 1 from public.people where id = p_person and organization_id = v_org) then raise exception 'Pessoa não encontrada.'; end if;
  update public.students set person_id = p_person where id = p_student;
end $$;

-- ---------------------------------------------------------------- média e situação
-- A média vai de 0 a 10, com todas as avaliações valendo o mesmo. A situação só fecha quando o professor encerra o curso.
create function app.course_result(c public.courses, p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('average', r.average, 'status', case
    when not c.finished then 'cursando'
    when c.passing_grade is null or r.total = 0 then 'concluido'
    when r.missing > 0 then 'falta_nota'
    when r.average >= c.passing_grade then 'aprovado'
    else 'recuperacao' end)
  from (select round(avg(g.grade / a.max_grade * 10), 1) as average, count(*) as total, count(*) filter (where g.grade is null) as missing
    from public.assessments a left join public.grades g on g.assessment_id = a.id and g.student_id = p_student where a.course_id = c.id) r
$$;
-- A formação só conclui quando todas as disciplinas publicadas foram concluídas.
create function app.program_result(p_program uuid, p_student uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when count(*) = 0 then 'cursando'
    when bool_and(s in ('aprovado', 'concluido')) then 'concluido'
    when bool_or(s = 'recuperacao') then 'recuperacao'
    else 'cursando' end
  from (select app.course_result(c, p_student) ->> 'status' as s from public.courses c where c.program_id = p_program and c.published) x
$$;

create function public.course_results(p_course uuid) returns table (student uuid, average numeric, status text)
language plpgsql stable security definer set search_path = '' as $$
declare c public.courses;
begin
  select * into c from public.courses where id = p_course;
  perform app.require_teacher(c.organization_id);
  return query select cs.student_id, (r.j ->> 'average')::numeric, r.j ->> 'status'
    from public.course_students cs cross join lateral (select app.course_result(c, cs.student_id) as j) r where cs.course_id = p_course;
end $$;

-- O boletim da formação: uma linha por aluno e disciplina.
create function public.program_results(p_program uuid) returns table (student uuid, course uuid, average numeric, status text, final text)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.programs where id = p_program));
  return query select ps.student_id, c.id, (r.j ->> 'average')::numeric, r.j ->> 'status', f.final
    from public.program_students ps
    cross join lateral (select app.program_result(p_program, ps.student_id) as final) f
    left join public.courses c on c.program_id = p_program and c.published
    left join lateral (select app.course_result(c, ps.student_id) as j) r on c.id is not null
    where ps.program_id = p_program;
end $$;

-- Para a ficha da pessoa: o que ela estuda e a situação. Sem notas e sem conversas.
create function public.person_courses(p_person uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare p public.people;
begin
  select * into p from public.people where id = p_person;
  if p.id is null or not coalesce((app.is_admin(p.organization_id) and app.in_scope(p.unit_id)) or p.id in (select app.visible_people()), false) then return '[]'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('title', c.title, 'program', g.title, 'status', app.course_result(c, s.id) ->> 'status',
      'lessons', (select count(*) from public.lessons where course_id = c.id),
      'seen', (select count(*) from public.lesson_views v join public.lessons l on l.id = v.lesson_id where l.course_id = c.id and v.student_id = s.id))
      order by g.title nulls last, c.program_position, c.created_at), '[]')
    from public.students s join public.course_students cs on cs.student_id = s.id join public.courses c on c.id = cs.course_id and c.published
    left join public.programs g on g.id = c.program_id where s.person_id = p.id);
end $$;

-- ---------------------------------------------------------------- formações
-- Quem está na formação entra em todas as disciplinas, também nas criadas depois.
create function app.sync_program(p_program uuid) returns void
language sql security definer set search_path = '' as $$
  insert into public.course_students (course_id, student_id, organization_id)
  select c.id, ps.student_id, c.organization_id from public.courses c join public.program_students ps on ps.program_id = c.program_id
  where c.program_id = p_program on conflict do nothing
$$;

create function public.save_program(p_id uuid, p_org uuid, p_title text, p_description text, p_enrollment boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid := p_org; v_base text; v_slug text; v_id uuid; n integer := 1; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select organization_id into v_org from public.programs where id = p_id; end if;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome da formação.'; end if;
  if p_id is not null then
    update public.programs set title = v_title, description = nullif(trim(p_description), ''), enrollment = coalesce(p_enrollment, false) where id = p_id;
    return p_id;
  end if;
  v_base := app.new_slug(v_title);
  if length(v_base) < 2 then v_base := 'formacao'; end if;
  v_slug := v_base;
  perform pg_advisory_xact_lock(hashtext('save_program'));
  while exists (select 1 from public.programs where organization_id = v_org and slug = v_slug) loop n := n + 1; v_slug := v_base || '-' || n; end loop;
  insert into public.programs (organization_id, slug, title, description, enrollment, created_by)
  values (v_org, v_slug, v_title, nullif(trim(p_description), ''), coalesce(p_enrollment, false), auth.uid()) returning id into v_id;
  return v_id;
end $$;

create function public.publish_program(p_id uuid, p_published boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.programs where id = p_id));
  if p_published and not exists (select 1 from public.courses where program_id = p_id and published) then
    raise exception 'Publique pelo menos uma disciplina antes.';
  end if;
  update public.programs set published = coalesce(p_published, false) where id = p_id;
end $$;

create function public.delete_program(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.programs where id = p_id));
  if exists (select 1 from public.program_students where program_id = p_id) then raise exception 'Esta formação tem alunos. Tire do site em vez de apagar.'; end if;
  if exists (select 1 from public.courses where program_id = p_id) then raise exception 'Apague ou tire as disciplinas desta formação antes.'; end if;
  delete from public.programs where id = p_id;
end $$;

create function public.move_discipline(p_id uuid, p_up boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.courses; o public.courses;
begin
  select * into c from public.courses where id = p_id;
  perform app.require_teacher(c.organization_id);
  perform 1 from public.programs where id = c.program_id for update;
  select * into c from public.courses where id = p_id;
  if p_up then select * into o from public.courses where program_id = c.program_id and program_position < c.program_position order by program_position desc limit 1;
  else select * into o from public.courses where program_id = c.program_id and program_position > c.program_position order by program_position limit 1; end if;
  if o.id is null then return; end if;
  update public.courses set program_position = case id when c.id then o.program_position else c.program_position end where id in (c.id, o.id);
end $$;

drop function public.save_course(uuid, uuid, text, text, text, boolean, boolean);
create function public.save_course(p_id uuid, p_org uuid, p_title text, p_description text, p_teacher text, p_enrollment boolean, p_open_lessons boolean,
  p_program uuid default null, p_passing numeric default null, p_finished boolean default false) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_org; v_old uuid; v_base text; v_slug text; v_id uuid := p_id; n integer := 1;
  v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select organization_id, program_id into v_org, v_old from public.courses where id = p_id for update; end if;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome do curso.'; end if;
  if p_passing not between 0 and 10 then raise exception 'A média mínima vai de 0 a 10.'; end if;
  if p_program is not null then
    perform 1 from public.programs where id = p_program and organization_id = v_org for update;
    if not found then raise exception 'Formação não encontrada.'; end if;
  end if;
  if p_id is null then
    v_base := trim(both '-' from left(regexp_replace(translate(lower(v_title), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+', '-', 'g'), 60));
    if length(v_base) < 2 then v_base := 'curso'; end if;
    v_slug := v_base;
    perform pg_advisory_xact_lock(hashtext('save_course'));
    while exists (select 1 from public.courses where organization_id = v_org and slug = v_slug) loop n := n + 1; v_slug := v_base || '-' || n; end loop;
    insert into public.courses (organization_id, slug, title, created_by) values (v_org, v_slug, v_title, auth.uid()) returning id into v_id;
  end if;
  update public.courses set title = v_title, description = nullif(trim(p_description), ''), teacher = nullif(trim(p_teacher), ''),
    enrollment = coalesce(p_enrollment, false), open_lessons = coalesce(p_open_lessons, false), passing_grade = p_passing, finished = coalesce(p_finished, false)
  where id = v_id;
  if p_program is distinct from v_old then
    update public.courses set program_id = p_program,
      program_position = case when p_program is null then 0 else (select coalesce(max(program_position), 0) + 1 from public.courses where program_id = p_program) end
    where id = v_id;
    perform app.sync_program(p_program);
  end if;
  return v_id;
end $$;

-- Só apaga o que ninguém usou. A disciplina recebe os alunos sozinha, então nela conta o que eles fizeram.
create or replace function public.delete_course(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare c public.courses;
begin
  select * into c from public.courses where id = p_id;
  perform app.require_teacher(c.organization_id);
  if exists (select 1 from public.course_students cs where cs.course_id = p_id
      and not exists (select 1 from public.program_students ps where ps.program_id = c.program_id and ps.student_id = cs.student_id))
    or exists (select 1 from public.lesson_views v join public.lessons l on l.id = v.lesson_id where l.course_id = p_id)
    or exists (select 1 from public.lesson_messages m join public.lessons l on l.id = m.lesson_id where l.course_id = p_id)
    or exists (select 1 from public.grades g join public.assessments a on a.id = g.assessment_id where a.course_id = p_id) then
    raise exception 'Este curso tem alunos. Tire do site em vez de apagar.';
  end if;
  delete from public.courses where id = p_id;
end $$;

-- O conteúdo pode ser só um arquivo, que chega depois de a aula existir. A tela confere se não ficou vazia.
create or replace function public.save_lesson(p_id uuid, p_course uuid, p_title text, p_body text, p_video text, p_material text, p_release date) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_course uuid := p_course; v_org uuid; v_id uuid := p_id; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select course_id into v_course from public.lessons where id = p_id; end if;
  select organization_id into v_org from public.courses where id = v_course for update;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 120 then raise exception 'Informe o nome da aula.'; end if;
  if p_id is not null then
    update public.lessons set title = v_title, body = nullif(trim(p_body), ''), video_id = nullif(p_video, ''), material_url = nullif(p_material, ''), release_on = p_release
    where id = p_id;
  else
    insert into public.lessons (organization_id, course_id, position, title, body, video_id, material_url, release_on)
    values (v_org, v_course, (select coalesce(max(position), 0) + 1 from public.lessons where course_id = v_course),
      v_title, nullif(trim(p_body), ''), nullif(p_video, ''), nullif(p_material, ''), p_release) returning id into v_id;
  end if;
  return v_id;
end $$;

-- ---------------------------------------------------------------- inscrições
create function app.find_student(p_org uuid, p_name text, p_phone text, out student uuid, out created boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_phone text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if length(v_name) not between 2 and 120 then raise exception 'Escreva o nome.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Confira o WhatsApp, com o DDD.'; end if;
  insert into public.students (organization_id, full_name, phone) values (p_org, v_name, v_phone)
  on conflict (organization_id, phone, split_part(lower(full_name), ' ', 1)) do nothing returning id into student;
  created := student is not null;
  if not created then
    select id into student from public.students where organization_id = p_org and phone = v_phone
      and split_part(lower(full_name), ' ', 1) = split_part(lower(v_name), ' ', 1);
  end if;
end $$;

create or replace function app.enroll(p_course public.courses, p_name text, p_phone text, out student uuid, out created boolean)
language plpgsql security definer set search_path = '' as $$
begin
  if p_course.program_id is not null then raise exception 'Esta disciplina faz parte de uma formação. A inscrição é na formação.'; end if;
  select f.student, f.created into student, created from app.find_student(p_course.organization_id, p_name, p_phone) f;
  insert into public.course_students (course_id, student_id, organization_id) values (p_course.id, student, p_course.organization_id) on conflict do nothing;
end $$;

create function app.join_program(p_program uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.program_students (program_id, student_id, organization_id) select p_program, p_student, organization_id from public.programs where id = p_program on conflict do nothing;
  perform app.sync_program(p_program);
end $$;

create function public.add_program_student(p_program uuid, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_student uuid;
begin
  select organization_id into v_org from public.programs where id = p_program;
  perform app.require_teacher(v_org);
  if not coalesce(p_consent, false) then raise exception 'Confirme que a pessoa autorizou o cadastro.'; end if;
  select f.student into v_student from app.find_student(v_org, p_name, p_phone) f;
  perform app.join_program(p_program, v_student);
  return v_student;
end $$;

create function app.leave_course(p_course uuid, p_student uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.grades g using public.assessments a where a.id = g.assessment_id and a.course_id = p_course and g.student_id = p_student;
  delete from public.lesson_views v using public.lessons l where l.id = v.lesson_id and l.course_id = p_course and v.student_id = p_student;
  delete from public.lesson_messages m using public.lessons l where l.id = m.lesson_id and l.course_id = p_course and m.student_id = p_student;
  delete from public.course_students where course_id = p_course and student_id = p_student;
$$;
-- Sem curso nem formação, o cadastro do aluno também some.
create function app.forget_student(p_student uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.students s where s.id = p_student and not exists (select 1 from public.course_students where student_id = p_student)
    and not exists (select 1 from public.program_students where student_id = p_student)
$$;

create or replace function public.remove_student(p_course uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.course_students where course_id = p_course and student_id = p_student));
  if exists (select 1 from public.program_students ps join public.courses c on c.program_id = ps.program_id where c.id = p_course and ps.student_id = p_student) then
    raise exception 'Este aluno está na formação inteira. Tire da formação.';
  end if;
  perform app.leave_course(p_course, p_student);
  perform app.forget_student(p_student);
end $$;

create function public.remove_program_student(p_program uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.program_students where program_id = p_program and student_id = p_student));
  delete from public.program_students where program_id = p_program and student_id = p_student;
  perform app.leave_course(c.id, p_student) from public.courses c where c.program_id = p_program;
  perform app.forget_student(p_student);
end $$;

-- ---------------------------------------------------------------- notas com comentário
-- p_grades: [{"student": "...", "grade": 8.5, "comment": "..."}]. Nota nula apaga a que havia.
create or replace function public.save_grades(p_assessment uuid, p_grades jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.assessments; g record; v_comment text;
begin
  select * into a from public.assessments where id = p_assessment for update;
  perform app.require_teacher(a.organization_id);
  for g in select * from jsonb_to_recordset(p_grades) as x(student uuid, grade numeric, comment text) loop
    v_comment := nullif(trim(g.comment), '');
    if not exists (select 1 from public.course_students where course_id = a.course_id and student_id = g.student) then raise exception 'Um dos alunos não está neste curso.'; end if;
    if g.grade is null then
      if v_comment is not null then raise exception 'Coloque a nota junto do comentário.'; end if;
      delete from public.grades where assessment_id = a.id and student_id = g.student;
    elsif g.grade < 0 or g.grade > a.max_grade then
      raise exception 'As notas desta avaliação vão de 0 a %.', replace(trim_scale(a.max_grade)::text, '.', ',');
    elsif length(v_comment) > 500 then raise exception 'O comentário vai até 500 letras.';
    else
      insert into public.grades (assessment_id, student_id, grade, comment, updated_by) values (a.id, g.student, g.grade, v_comment, auth.uid())
      on conflict (assessment_id, student_id) do update set grade = excluded.grade, comment = excluded.comment, updated_at = now(), updated_by = excluded.updated_by
      where (grades.grade, grades.comment) is distinct from (excluded.grade, excluded.comment);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- perguntas e respostas
create function public.answer_student(p_lesson uuid, p_student uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_body text := trim(coalesce(p_body, ''));
begin
  select l.organization_id into v_org from public.lessons l join public.course_students cs on cs.course_id = l.course_id and cs.student_id = p_student where l.id = p_lesson;
  perform app.require_teacher(v_org);
  if length(v_body) not between 1 and 3000 then raise exception 'Escreva a resposta, com até 3.000 letras.'; end if;
  update public.lesson_messages set done = true where lesson_id = p_lesson and student_id = p_student and not from_team;
  insert into public.lesson_messages (organization_id, lesson_id, student_id, from_team, body, created_by) values (v_org, p_lesson, p_student, true, v_body, auth.uid());
end $$;

-- Quando não precisa de resposta, como um "obrigado".
create function public.dismiss_question(p_lesson uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.lessons where id = p_lesson));
  update public.lesson_messages set done = true where lesson_id = p_lesson and student_id = p_student and not from_team;
end $$;

-- A aula, se estiver liberada para o dono do link.
create function app.student_lesson(p_token uuid, p_lesson uuid, out student uuid, out org uuid)
language sql stable security definer set search_path = '' as $$
  select s.id, s.organization_id from public.students s
    join public.course_students cs on cs.student_id = s.id
    join public.courses c on c.id = cs.course_id and c.published
    join public.lessons l on l.course_id = c.id and l.id = p_lesson and (l.release_on is null or l.release_on <= app.org_today(l.organization_id))
  where s.token = p_token
$$;

create function public.ask_teacher(p_token uuid, p_lesson uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
declare r record; v_body text := trim(coalesce(p_body, ''));
begin
  select * into r from app.student_lesson(p_token, p_lesson);
  if r.student is null then raise exception 'Esta aula não está liberada para você.'; end if;
  if length(v_body) not between 1 and 3000 then raise exception 'Escreva a mensagem, com até 3.000 letras.'; end if;
  perform 1 from public.students where id = r.student for update;
  if (select count(*) from public.lesson_messages where student_id = r.student and not from_team and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'Você mandou muitas mensagens agora. Tente de novo mais tarde.';
  end if;
  insert into public.lesson_messages (organization_id, lesson_id, student_id, from_team, body) values (r.org, p_lesson, r.student, false, v_body);
end $$;

create function public.read_answers(p_token uuid, p_lesson uuid) returns void
language sql security definer set search_path = '' as $$
  update public.lesson_messages m set done = true from public.students s
  where s.token = p_token and m.student_id = s.id and m.lesson_id = p_lesson and m.from_team and not m.done
$$;

alter table public.notices_off drop constraint notices_off_kind_check;
alter table public.notices_off add constraint notices_off_kind_check check (kind in ('arca_antes', 'arca_depois', 'arcas_semana', 'visitante_novo', 'visitante_responsavel',
  'visitante_prazo', 'encaminhamento', 'escala_servir', 'escala_recusa', 'escala_pendente', 'evento_vespera', 'ensinai_inscricao', 'ensinai_pergunta', 'contas_vencer', 'despesa_aprovar'));

-- Os celulares da equipe do Ensinai, para o aviso de aluno novo (p_kind = ensinai_inscricao) ou de pergunta.
create function public.ensinai_devices(p_kind text) returns table (endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = '' as $$
  select v.* from public.sectors s cross join lateral public.sector_notice_devices(s.id, p_kind) v
  where s.slug = 'ensinai' and s.organization_id = (select o.id from public.organizations o order by o.created_at limit 1)
$$;

-- ---------------------------------------------------------------- site e portal
create or replace function app.course_lessons(p_course public.courses, p_full boolean, p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(
    jsonb_build_object('id', l.id, 'title', l.title, 'release_on', case when l.release_on > d.today then l.release_on end)
    || case when p_full and (l.release_on is null or l.release_on <= d.today)
      then jsonb_build_object('body', l.body, 'video', l.video_id, 'material', l.material_url,
        'files', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'name', f.name) order by f.created_at), '[]') from public.lesson_files f where f.lesson_id = l.id),
        'chat', (select coalesce(jsonb_agg(jsonb_build_object('team', m.from_team, 'body', m.body, 'at', m.created_at) order by m.created_at), '[]') from public.lesson_messages m where m.lesson_id = l.id and m.student_id = p_student),
        'answered', exists (select 1 from public.lesson_messages m where m.lesson_id = l.id and m.student_id = p_student and m.from_team and not m.done),
        'seen', exists (select 1 from public.lesson_views v where v.lesson_id = l.id and v.student_id = p_student))
      else '{}' end
    order by l.position), '[]')
  from public.lessons l cross join (select app.org_today(p_course.organization_id) as today) d where l.course_id = p_course.id
$$;

create or replace function app.public_course(c public.courses) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('slug', c.slug, 'title', c.title, 'description', c.description, 'teacher', c.teacher,
    'enrollment', c.enrollment and c.program_id is null, 'open', c.open_lessons, 'lessons', (select count(*) from public.lessons where course_id = c.id),
    'program', (select jsonb_build_object('slug', g.slug, 'title', g.title) from public.programs g where g.id = c.program_id and g.published))
$$;

create function app.public_program(g public.programs) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('kind', 'formacao', 'slug', g.slug, 'title', g.title, 'description', g.description, 'enrollment', g.enrollment, 'open', false, 'teacher', null,
    'lessons', (select count(*) from public.lessons l join public.courses c on c.id = l.course_id where c.program_id = g.id and c.published),
    'disciplines', (select count(*) from public.courses c where c.program_id = g.id and c.published))
$$;

-- As formações primeiro, depois os cursos avulsos. A disciplina aparece dentro da formação.
create or replace function public.public_courses() returns jsonb
language sql stable security definer set search_path = '' as $$
  with org as (select id from public.organizations order by created_at limit 1), items as (
    select 0 as kind, g.created_at, app.public_program(g) as j from public.programs g join org on org.id = g.organization_id where g.published and g.enrollment
    union all
    select 1, c.created_at, app.public_course(c) from public.courses c join org on org.id = c.organization_id
    where c.published and c.program_id is null and (c.enrollment or c.open_lessons))
  select coalesce(jsonb_agg(j order by kind, created_at desc), '[]') from items
$$;

create function public.program_by_slug(p_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select app.public_program(g) || jsonb_build_object('list', (select coalesce(jsonb_agg(app.public_course(c) order by c.program_position), '[]') from public.courses c where c.program_id = g.id and c.published))
  from public.programs g where g.slug = p_slug and g.published and g.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

-- Como na inscrição do curso, quem já era aluno não recebe o link de novo.
create function public.enroll_in_program(p_slug text, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare g public.programs; r record;
begin
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para se inscrever.'; end if;
  select * into g from public.programs where slug = p_slug and published
    and organization_id = (select id from public.organizations order by created_at limit 1) for update;
  if g.id is null or not g.enrollment then raise exception 'As inscrições desta formação estão encerradas.'; end if;
  if (select count(*) from public.program_students where program_id = g.id and created_at > now() - interval '1 hour') >= 300 then
    raise exception 'Recebemos muitas inscrições agora. Tente de novo daqui a pouco.';
  end if;
  select * into r from app.find_student(g.organization_id, p_name, p_phone);
  perform app.join_program(g.id, r.student);
  return case when r.created then (select token from public.students where id = r.student) end;
end $$;

create or replace function public.student_portal(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', s.full_name,
    'programs', (select coalesce(jsonb_agg(jsonb_build_object('slug', g.slug, 'title', g.title, 'status', app.program_result(g.id, s.id)) order by ps.created_at desc), '[]')
      from public.program_students ps join public.programs g on g.id = ps.program_id where ps.student_id = s.id),
    'courses', (select coalesce(jsonb_agg(app.public_course(c) || jsonb_build_object(
        'in', (select g.slug from public.programs g join public.program_students ps on ps.program_id = g.id and ps.student_id = s.id where g.id = c.program_id),
        'list', app.course_lessons(c, true, s.id),
        'result', app.course_result(c, s.id) || jsonb_build_object('passing', c.passing_grade),
        'grades', (select coalesce(jsonb_agg(jsonb_build_object('title', a.title, 'max', a.max_grade, 'grade', g.grade, 'comment', g.comment) order by a.created_at), '[]')
          from public.assessments a left join public.grades g on g.assessment_id = a.id and g.student_id = s.id where a.course_id = c.id))
        order by c.program_position, cs.created_at desc), '[]')
      from public.course_students cs join public.courses c on c.id = cs.course_id where cs.student_id = s.id and c.published),
    'others', (select coalesce(jsonb_agg(x.j order by x.kind, x.created_at desc), '[]') from (
      select 0 as kind, g.created_at, app.public_program(g) as j from public.programs g where g.organization_id = s.organization_id and g.published and g.enrollment
        and not exists (select 1 from public.program_students ps where ps.program_id = g.id and ps.student_id = s.id)
      union all
      select 1, c.created_at, app.public_course(c) from public.courses c where c.organization_id = s.organization_id and c.published and c.enrollment and c.program_id is null
        and not exists (select 1 from public.course_students cs where cs.course_id = c.id and cs.student_id = s.id)) x))
  from public.students s where s.token = p_token
$$;

create or replace function public.student_enroll(p_token uuid, p_slug text) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.students; c public.courses;
begin
  select * into s from public.students where token = p_token;
  select * into c from public.courses where organization_id = s.organization_id and slug = p_slug and published and enrollment and program_id is null;
  if c.id is null then raise exception 'As inscrições deste curso estão encerradas.'; end if;
  insert into public.course_students (course_id, student_id, organization_id) values (c.id, s.id, s.organization_id) on conflict do nothing;
end $$;
create function public.student_join_program(p_token uuid, p_slug text) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.students; v_id uuid;
begin
  select * into s from public.students where token = p_token;
  select id into v_id from public.programs where organization_id = s.organization_id and slug = p_slug and published and enrollment;
  if v_id is null then raise exception 'As inscrições desta formação estão encerradas.'; end if;
  perform app.join_program(v_id, s.id);
end $$;

-- O caminho do arquivo, se a aula estiver liberada para quem pediu.
create function public.student_file(p_token uuid, p_file uuid) returns table (path text, name text)
language sql stable security definer set search_path = '' as $$
  select f.path, f.name from public.lesson_files f cross join lateral app.student_lesson(p_token, f.lesson_id) r where f.id = p_file and r.student is not null
$$;
create function public.open_file(p_slug text, p_file uuid) returns table (path text, name text)
language sql stable security definer set search_path = '' as $$
  select f.path, f.name from public.lesson_files f join public.lessons l on l.id = f.lesson_id join public.courses c on c.id = l.course_id
  where f.id = p_file and c.slug = p_slug and c.published and c.open_lessons and (l.release_on is null or l.release_on <= app.org_today(l.organization_id))
    and c.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals', 'events', 'event_registrations', 'kids', 'kid_checkins',
        'courses', 'lessons', 'students', 'assessments', 'programs', 'lesson_files'))
);

-- ---------------------------------------------------------------- permissões
revoke execute on function
  app.person_of_student(uuid, text, text), app.link_new_student(), app.link_new_person(), app.course_result(public.courses, uuid), app.program_result(uuid, uuid), app.sync_program(uuid),
  app.find_student(uuid, text, text), app.join_program(uuid, uuid), app.leave_course(uuid, uuid), app.forget_student(uuid), app.student_lesson(uuid, uuid), app.public_program(public.programs),
  public.add_lesson_file(uuid, text, text), public.delete_lesson_file(uuid), public.link_student(uuid, uuid), public.course_results(uuid), public.program_results(uuid), public.person_courses(uuid),
  public.save_program(uuid, uuid, text, text, boolean), public.publish_program(uuid, boolean), public.delete_program(uuid), public.move_discipline(uuid, boolean),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean, uuid, numeric, boolean), public.add_program_student(uuid, text, text, boolean), public.remove_program_student(uuid, uuid),
  public.answer_student(uuid, uuid, text), public.dismiss_question(uuid, uuid),
  public.ask_teacher(uuid, uuid, text), public.read_answers(uuid, uuid), public.ensinai_devices(text), public.program_by_slug(text), public.enroll_in_program(text, text, text, boolean),
  public.student_join_program(uuid, text), public.student_file(uuid, uuid), public.open_file(text, uuid)
  from public, anon, authenticated;
grant execute on function
  public.add_lesson_file(uuid, text, text), public.delete_lesson_file(uuid), public.link_student(uuid, uuid), public.course_results(uuid), public.program_results(uuid), public.person_courses(uuid),
  public.save_program(uuid, uuid, text, text, boolean), public.publish_program(uuid, boolean), public.delete_program(uuid), public.move_discipline(uuid, boolean),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean, uuid, numeric, boolean), public.add_program_student(uuid, text, text, boolean), public.remove_program_student(uuid, uuid),
  public.answer_student(uuid, uuid, text), public.dismiss_question(uuid, uuid) to authenticated;
grant execute on function
  public.ask_teacher(uuid, uuid, text), public.read_answers(uuid, uuid), public.ensinai_devices(text), public.program_by_slug(text), public.enroll_in_program(text, text, text, boolean),
  public.student_join_program(uuid, text), public.student_file(uuid, uuid), public.open_file(text, uuid) to service_role;
