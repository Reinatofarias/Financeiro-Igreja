-- Proclamai360: Ensinai. Cursos com aulas em vídeo, notas e portal do aluno.
-- O vídeo fica no YouTube (pode ser não listado) e aqui só entra o código dele.
-- O aluno não tem senha: a inscrição devolve um link pessoal, que abre as aulas, o andamento e as notas.

create table public.courses (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  slug text not null check (slug ~ '^[a-z0-9-]{2,70}$'),
  title text not null check (length(title) between 2 and 100),
  description text check (length(description) <= 3000),
  teacher text check (length(teacher) <= 120),
  published boolean not null default false,
  enrollment boolean not null default true,                  -- aceita novos alunos
  open_lessons boolean not null default false,               -- qualquer pessoa assiste, sem inscrição
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (organization_id, id),
  unique (organization_id, slug)
);

create table public.lessons (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  course_id uuid not null,
  position integer not null,
  title text not null check (length(title) between 2 and 120),
  body text check (length(body) <= 5000),
  video_id text check (video_id ~ '^[A-Za-z0-9_-]{11}$'),
  material_url text check (length(material_url) <= 1000 and material_url ~ '^https://'),
  release_on date,                                           -- vazio: já liberada
  created_at timestamptz not null default now(),
  foreign key (organization_id, course_id) references public.courses (organization_id, id) on delete cascade
);
create index lessons_course_idx on public.lessons (course_id, position);

create table public.students (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (id) on delete restrict,
  token uuid not null unique default gen_random_uuid(),      -- o link do portal
  full_name text not null check (length(full_name) between 2 and 120),
  phone text not null check (phone ~ '^\d{10,13}$'),
  created_at timestamptz not null default now(),             -- também é quando autorizou o uso dos dados
  unique (organization_id, id)
);
create unique index students_same_person on public.students (organization_id, phone, split_part(lower(full_name), ' ', 1));

create table public.course_students (
  course_id uuid not null,
  student_id uuid not null,
  organization_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (course_id, student_id),
  foreign key (organization_id, course_id) references public.courses (organization_id, id) on delete cascade,
  foreign key (organization_id, student_id) references public.students (organization_id, id) on delete cascade
);
create index course_students_student_idx on public.course_students (student_id);

create table public.lesson_views (
  lesson_id uuid not null references public.lessons (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  seen_at timestamptz not null default now(),
  primary key (lesson_id, student_id)
);
create index lesson_views_student_idx on public.lesson_views (student_id);

create table public.assessments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  course_id uuid not null,
  title text not null check (length(title) between 2 and 100),
  max_grade numeric(5, 2) not null default 10 check (max_grade > 0 and max_grade <= 100),
  created_at timestamptz not null default now(),
  foreign key (organization_id, course_id) references public.courses (organization_id, id) on delete cascade
);
create index assessments_course_idx on public.assessments (course_id, created_at);

create table public.grades (
  assessment_id uuid not null references public.assessments (id) on delete cascade,
  student_id uuid not null references public.students (id) on delete cascade,
  grade numeric(5, 2) not null check (grade >= 0),
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users (id) on delete set null,
  primary key (assessment_id, student_id)
);
create index grades_student_idx on public.grades (student_id);

-- ---------------------------------------------------------------- autorização
create function app.teaches(p_org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(app.oversees(p_org) or exists (
    select 1 from public.sectors s where s.organization_id = p_org and s.slug = 'ensinai' and app.leads_sector(s.id)), false)
$$;
-- Levanta o erro de uma vez, para as funções abaixo.
create function app.require_teacher(p_org uuid) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_org is null or not app.teaches(p_org) then raise exception 'Você não cuida do Ensinai.' using errcode = '42501'; end if;
end $$;

alter table public.courses enable row level security;
alter table public.lessons enable row level security;
alter table public.students enable row level security;
alter table public.course_students enable row level security;
alter table public.lesson_views enable row level security;
alter table public.assessments enable row level security;
alter table public.grades enable row level security;
revoke all on public.courses, public.lessons, public.students, public.course_students, public.lesson_views, public.assessments, public.grades from anon, authenticated;
grant select on public.courses, public.lessons, public.students, public.course_students, public.lesson_views, public.assessments, public.grades to authenticated;
create policy courses_select on public.courses for select to authenticated using (app.teaches(organization_id));
create policy lessons_select on public.lessons for select to authenticated using (app.teaches(organization_id));
create policy students_select on public.students for select to authenticated using (app.teaches(organization_id));
create policy course_students_select on public.course_students for select to authenticated using (app.teaches(organization_id));
create policy assessments_select on public.assessments for select to authenticated using (app.teaches(organization_id));
create policy lesson_views_select on public.lesson_views for select to authenticated
  using (exists (select 1 from public.lessons l where l.id = lesson_id)); -- vale o RLS da aula
create policy grades_select on public.grades for select to authenticated
  using (exists (select 1 from public.assessments a where a.id = assessment_id)); -- vale o RLS da avaliação

-- ---------------------------------------------------------------- cursos e aulas
-- Cria (sem p_id) ou altera. O endereço nasce do título e não muda depois, porque já pode ter sido enviado.
create function public.save_course(p_id uuid, p_org uuid, p_title text, p_description text, p_teacher text, p_enrollment boolean, p_open_lessons boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid := p_org; v_base text; v_slug text; v_id uuid; n integer := 1;
  v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select organization_id into v_org from public.courses where id = p_id; end if;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome do curso.'; end if;
  if p_id is not null then
    update public.courses set title = v_title, description = nullif(trim(p_description), ''), teacher = nullif(trim(p_teacher), ''),
      enrollment = coalesce(p_enrollment, false), open_lessons = coalesce(p_open_lessons, false) where id = p_id;
    return p_id;
  end if;
  v_base := trim(both '-' from left(regexp_replace(translate(lower(v_title), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+', '-', 'g'), 60));
  if length(v_base) < 2 then v_base := 'curso'; end if;
  v_slug := v_base;
  perform pg_advisory_xact_lock(hashtext('save_course'));
  while exists (select 1 from public.courses where organization_id = v_org and slug = v_slug) loop
    n := n + 1; v_slug := v_base || '-' || n;
  end loop;
  insert into public.courses (organization_id, slug, title, description, teacher, enrollment, open_lessons, created_by)
  values (v_org, v_slug, v_title, nullif(trim(p_description), ''), nullif(trim(p_teacher), ''), coalesce(p_enrollment, false), coalesce(p_open_lessons, false), auth.uid())
  returning id into v_id;
  return v_id;
end $$;

create function public.publish_course(p_id uuid, p_published boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.courses where id = p_id));
  if p_published and not exists (select 1 from public.lessons where course_id = p_id) then
    raise exception 'Coloque pelo menos uma aula antes de publicar.';
  end if;
  update public.courses set published = coalesce(p_published, false) where id = p_id;
end $$;

-- Só apaga o que ninguém usou.
create function public.delete_course(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.courses where id = p_id));
  if exists (select 1 from public.course_students where course_id = p_id) then
    raise exception 'Este curso tem alunos. Tire do site em vez de apagar.';
  end if;
  delete from public.courses where id = p_id;
end $$;

create function public.save_lesson(p_id uuid, p_course uuid, p_title text, p_body text, p_video text, p_material text, p_release date) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_course uuid := p_course; v_org uuid; v_id uuid := p_id; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select course_id into v_course from public.lessons where id = p_id; end if;
  select organization_id into v_org from public.courses where id = v_course for update;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 120 then raise exception 'Informe o nome da aula.'; end if;
  if nullif(trim(p_body), '') is null and nullif(p_video, '') is null and nullif(p_material, '') is null then
    raise exception 'Coloque o vídeo, o texto ou o material da aula.';
  end if;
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

-- Troca de lugar com a aula vizinha.
create function public.move_lesson(p_id uuid, p_up boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.lessons; o public.lessons;
begin
  select * into l from public.lessons where id = p_id;
  perform app.require_teacher(l.organization_id);
  perform 1 from public.courses where id = l.course_id for update;
  select * into l from public.lessons where id = p_id;
  if p_up then select * into o from public.lessons where course_id = l.course_id and position < l.position order by position desc limit 1;
  else select * into o from public.lessons where course_id = l.course_id and position > l.position order by position limit 1; end if;
  if o.id is null then return; end if;
  update public.lessons set position = case id when l.id then o.position else l.position end where id in (l.id, o.id);
end $$;

create function public.delete_lesson(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.lessons where id = p_id));
  delete from public.lessons where id = p_id;
end $$;

-- ---------------------------------------------------------------- alunos
-- Acha pelo WhatsApp e primeiro nome, ou cadastra; depois põe no curso. `created` diz se o aluno é novo no Ensinai.
create function app.enroll(p_course public.courses, p_name text, p_phone text, out student uuid, out created boolean)
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := regexp_replace(trim(coalesce(p_name, '')), '\s+', ' ', 'g');
  v_phone text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if length(v_name) not between 2 and 120 then raise exception 'Escreva o nome.'; end if;
  if v_phone !~ '^\d{10,13}$' then raise exception 'Confira o WhatsApp, com o DDD.'; end if;
  insert into public.students (organization_id, full_name, phone) values (p_course.organization_id, v_name, v_phone)
  on conflict (organization_id, phone, split_part(lower(full_name), ' ', 1)) do nothing returning id into student;
  created := student is not null;
  if not created then
    select id into student from public.students where organization_id = p_course.organization_id and phone = v_phone
      and split_part(lower(full_name), ' ', 1) = split_part(lower(v_name), ' ', 1);
  end if;
  insert into public.course_students (course_id, student_id, organization_id) values (p_course.id, student, p_course.organization_id) on conflict do nothing;
end $$;

create function public.add_student(p_course uuid, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.courses; r record;
begin
  select * into c from public.courses where id = p_course;
  perform app.require_teacher(c.organization_id);
  if not coalesce(p_consent, false) then raise exception 'Confirme que a pessoa autorizou o cadastro.'; end if;
  select * into r from app.enroll(c, p_name, p_phone);
  return r.student;
end $$;

-- Tira do curso com as notas e o andamento dele. Sem outro curso, o cadastro do aluno também some.
create function public.remove_student(p_course uuid, p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.course_students where course_id = p_course and student_id = p_student));
  delete from public.grades g using public.assessments a where a.id = g.assessment_id and a.course_id = p_course and g.student_id = p_student;
  delete from public.lesson_views v using public.lessons l where l.id = v.lesson_id and l.course_id = p_course and v.student_id = p_student;
  delete from public.course_students where course_id = p_course and student_id = p_student;
  delete from public.students s where s.id = p_student and not exists (select 1 from public.course_students where student_id = p_student);
end $$;

-- Se o link do aluno vazar, este cria outro e o antigo para de funcionar.
create function public.renew_student_link(p_student uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.students where id = p_student));
  update public.students set token = gen_random_uuid() where id = p_student;
end $$;

-- ---------------------------------------------------------------- avaliações e notas
create function public.save_assessment(p_id uuid, p_course uuid, p_title text, p_max numeric) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_course uuid := p_course; v_org uuid; v_id uuid := p_id; v_title text := regexp_replace(trim(coalesce(p_title, '')), '\s+', ' ', 'g');
begin
  if p_id is not null then select course_id into v_course from public.assessments where id = p_id; end if;
  select organization_id into v_org from public.courses where id = v_course;
  perform app.require_teacher(v_org);
  if length(v_title) not between 2 and 100 then raise exception 'Informe o nome da avaliação.'; end if;
  if p_max is null or p_max <= 0 or p_max > 100 then raise exception 'A nota máxima vai até 100.'; end if;
  if p_id is not null then
    if exists (select 1 from public.grades where assessment_id = p_id and grade > p_max) then raise exception 'Já há notas maiores que esse máximo.'; end if;
    update public.assessments set title = v_title, max_grade = p_max where id = p_id;
  else
    insert into public.assessments (organization_id, course_id, title, max_grade) values (v_org, v_course, v_title, p_max) returning id into v_id;
  end if;
  return v_id;
end $$;

create function public.delete_assessment(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require_teacher((select organization_id from public.assessments where id = p_id));
  delete from public.assessments where id = p_id;
end $$;

-- p_grades: [{"student": "...", "grade": 8.5}]. Nota nula apaga a que havia.
create function public.save_grades(p_assessment uuid, p_grades jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare a public.assessments; g record;
begin
  select * into a from public.assessments where id = p_assessment for update;
  perform app.require_teacher(a.organization_id);
  for g in select * from jsonb_to_recordset(p_grades) as x(student uuid, grade numeric) loop
    if not exists (select 1 from public.course_students where course_id = a.course_id and student_id = g.student) then raise exception 'Um dos alunos não está neste curso.'; end if;
    if g.grade is null then
      delete from public.grades where assessment_id = a.id and student_id = g.student;
    elsif g.grade < 0 or g.grade > a.max_grade then
      raise exception 'As notas desta avaliação vão de 0 a %.', replace(trim_scale(a.max_grade)::text, '.', ',');
    else
      insert into public.grades (assessment_id, student_id, grade, updated_by) values (a.id, g.student, g.grade, auth.uid())
      on conflict (assessment_id, student_id) do update set grade = excluded.grade, updated_at = now(), updated_by = excluded.updated_by
      where grades.grade <> excluded.grade;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- site e portal do aluno, sem login (só o servidor chama)
-- As aulas em ordem. O conteúdo só vai junto quando a aula está liberada e p_full.
create function app.course_lessons(p_course public.courses, p_full boolean, p_student uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(
    jsonb_build_object('id', l.id, 'title', l.title, 'release_on', case when l.release_on > d.today then l.release_on end)
    || case when p_full and (l.release_on is null or l.release_on <= d.today)
      then jsonb_build_object('body', l.body, 'video', l.video_id, 'material', l.material_url,
        'seen', exists (select 1 from public.lesson_views v where v.lesson_id = l.id and v.student_id = p_student))
      else '{}' end
    order by l.position), '[]')
  from public.lessons l cross join (select app.org_today(p_course.organization_id) as today) d where l.course_id = p_course.id
$$;

create function app.public_course(c public.courses) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('slug', c.slug, 'title', c.title, 'description', c.description, 'teacher', c.teacher,
    'enrollment', c.enrollment, 'open', c.open_lessons, 'lessons', (select count(*) from public.lessons where course_id = c.id))
$$;

create function public.public_courses() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(app.public_course(c) order by c.created_at desc), '[]') from public.courses c
  where c.published and (c.enrollment or c.open_lessons)
    and c.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

create function public.course_by_slug(p_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select app.public_course(c) || jsonb_build_object('list', app.course_lessons(c, c.open_lessons, null)) from public.courses c
  where c.slug = p_slug and c.published
    and c.organization_id = (select id from public.organizations order by created_at limit 1)
$$;

-- Devolve o link do aluno novo. Quem já era aluno fica inscrito, mas recebe nulo: o link dele mostra as notas e não sai para qualquer um que saiba o telefone.
create function public.enroll_in_course(p_slug text, p_name text, p_phone text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare c public.courses; r record;
begin
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para se inscrever.'; end if;
  select * into c from public.courses where slug = p_slug and published
    and organization_id = (select id from public.organizations order by created_at limit 1) for update;
  if c.id is null or not c.enrollment then raise exception 'As inscrições deste curso estão encerradas.'; end if;
  if (select count(*) from public.course_students where course_id = c.id and created_at > now() - interval '1 hour') >= 300 then
    raise exception 'Recebemos muitas inscrições agora. Tente de novo daqui a pouco.';
  end if;
  select * into r from app.enroll(c, p_name, p_phone);
  return case when r.created then (select token from public.students where id = r.student) end;
end $$;

create function public.student_portal(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('name', s.full_name,
    'courses', (select coalesce(jsonb_agg(app.public_course(c) || jsonb_build_object(
        'list', app.course_lessons(c, true, s.id),
        'grades', (select coalesce(jsonb_agg(jsonb_build_object('title', a.title, 'max', a.max_grade, 'grade', g.grade) order by a.created_at), '[]')
          from public.assessments a left join public.grades g on g.assessment_id = a.id and g.student_id = s.id where a.course_id = c.id))
        order by cs.created_at desc), '[]')
      from public.course_students cs join public.courses c on c.id = cs.course_id where cs.student_id = s.id and c.published),
    'others', (select coalesce(jsonb_agg(app.public_course(c) order by c.created_at desc), '[]') from public.courses c
      where c.organization_id = s.organization_id and c.published and c.enrollment
        and not exists (select 1 from public.course_students cs where cs.course_id = c.id and cs.student_id = s.id)))
  from public.students s where s.token = p_token
$$;

-- Aluno que já tem o link entra em outro curso com um toque.
create function public.student_enroll(p_token uuid, p_slug text) returns void
language plpgsql security definer set search_path = '' as $$
declare s public.students; c public.courses;
begin
  select * into s from public.students where token = p_token;
  select * into c from public.courses where organization_id = s.organization_id and slug = p_slug and published and enrollment;
  if c.id is null then raise exception 'As inscrições deste curso estão encerradas.'; end if;
  insert into public.course_students (course_id, student_id, organization_id) values (c.id, s.id, s.organization_id) on conflict do nothing;
end $$;

create function public.mark_lesson(p_token uuid, p_lesson uuid, p_seen boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare v_student uuid;
begin
  select s.id into v_student from public.students s
    join public.course_students cs on cs.student_id = s.id
    join public.courses c on c.id = cs.course_id and c.published
    join public.lessons l on l.course_id = c.id and l.id = p_lesson and (l.release_on is null or l.release_on <= app.org_today(l.organization_id))
  where s.token = p_token;
  if v_student is null then raise exception 'Esta aula não está liberada para você.'; end if;
  if p_seen then insert into public.lesson_views (lesson_id, student_id) values (p_lesson, v_student) on conflict do nothing;
  else delete from public.lesson_views where lesson_id = p_lesson and student_id = v_student; end if;
end $$;

-- ---------------------------------------------------------------- auditoria
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    when p_table = 'sector_referrals' then p_row - 'note' - 'person_id'
    when p_table = 'event_registrations' then p_row - 'token' - 'full_name' - 'phone'
    when p_table = 'kids' then p_row - 'full_name' - 'birth_date' - 'care' - 'guardian_name' - 'guardian_phone' - 'pickup'
    when p_table = 'kid_checkins' then p_row - 'code' - 'out_note'
    when p_table = 'students' then p_row - 'token' - 'full_name' - 'phone'
    else p_row
  end
$$;
create trigger audit_courses after insert or update or delete on public.courses for each row execute function app.audit();
create trigger audit_lessons after insert or update or delete on public.lessons for each row execute function app.audit();
create trigger audit_students after update or delete on public.students for each row execute function app.audit();
create trigger audit_assessments after insert or update or delete on public.assessments for each row execute function app.audit();
alter policy audit_log_select on public.audit_log using (
  app.is_admin(organization_id)
  or (app.can(organization_id, app.roles_sensitive_read())
      and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings', 'prayer_requests', 'visitor_journeys', 'sector_referrals', 'events', 'event_registrations', 'kids', 'kid_checkins',
        'courses', 'lessons', 'students', 'assessments'))
);

-- ---------------------------------------------------------------- permissões
revoke execute on function
  app.teaches(uuid), app.require_teacher(uuid), app.enroll(public.courses, text, text), app.course_lessons(public.courses, boolean, uuid), app.public_course(public.courses),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean), public.publish_course(uuid, boolean), public.delete_course(uuid),
  public.save_lesson(uuid, uuid, text, text, text, text, date), public.move_lesson(uuid, boolean), public.delete_lesson(uuid),
  public.add_student(uuid, text, text, boolean), public.remove_student(uuid, uuid), public.renew_student_link(uuid),
  public.save_assessment(uuid, uuid, text, numeric), public.delete_assessment(uuid), public.save_grades(uuid, jsonb),
  public.public_courses(), public.course_by_slug(text), public.enroll_in_course(text, text, text, boolean), public.student_portal(uuid),
  public.student_enroll(uuid, text), public.mark_lesson(uuid, uuid, boolean)
  from public, anon, authenticated;
grant execute on function
  app.teaches(uuid),
  public.save_course(uuid, uuid, text, text, text, boolean, boolean), public.publish_course(uuid, boolean), public.delete_course(uuid),
  public.save_lesson(uuid, uuid, text, text, text, text, date), public.move_lesson(uuid, boolean), public.delete_lesson(uuid),
  public.add_student(uuid, text, text, boolean), public.remove_student(uuid, uuid), public.renew_student_link(uuid),
  public.save_assessment(uuid, uuid, text, numeric), public.delete_assessment(uuid), public.save_grades(uuid, jsonb) to authenticated;
grant execute on function
  public.public_courses(), public.course_by_slug(text), public.enroll_in_course(text, text, text, boolean), public.student_portal(uuid),
  public.student_enroll(uuid, text), public.mark_lesson(uuid, uuid, boolean) to service_role;
