import "server-only";
import { listSectors } from "../data";
import type { ChurchContext } from "@/lib/auth/church";
import type { ChatMessage, LessonFile, Result, Status } from "@/lib/courses";
import { createClient } from "@/lib/supabase/server";

export type Program = { id: string; slug: string; title: string; description: string | null; published: boolean; enrollment: boolean };
export type Course = { id: string; slug: string; title: string; description: string | null; teacher: string | null; published: boolean; enrollment: boolean; open_lessons: boolean; passing_grade: number | null; finished: boolean; program_id: string | null };
export type CourseRow = Course & { lessons: number; students: number };
export type Lesson = { id: string; title: string; body: string | null; video_id: string | null; material_url: string | null; release_on: string | null; files: LessonFile[] };
export type Student = { id: string; full_name: string; phone: string; token: string; person_id: string | null };
export type CourseStudent = Student & { seen: number; result?: Result };
export type ProgramStudent = Student & { final: Status; courses: Record<string, Result> };
/** A conversa de um aluno sobre uma aula. `waiting`: a equipe ainda não respondeu. `unread`: o aluno ainda não leu a resposta. */
export type Thread = { lesson: { id: string; title: string }; course: { id: string; title: string }; student: { id: string; full_name: string; phone: string; token: string }; messages: ChatMessage[]; waiting: boolean; unread: boolean };
export type Assessment = { id: string; title: string; max_grade: number; grades: Record<string, { grade: number; comment: string | null }> };
const COLUMNS = "id, slug, title, description, teacher, published, enrollment, open_lessons, passing_grade, finished, program_id";
const PROGRAM_COLUMNS = "id, slug, title, description, published, enrollment";

/** Quem cuida do Ensinai: a equipe do setor, administradores e o pastor presidente. Os cursos são da igreja toda. O banco confere de novo. */
export async function teaches(me: ChurchContext): Promise<boolean> {
  if (me.wholeChurch) return true;
  if (!me.grants.some((g) => g.level === "lider_setor")) return false;
  const sector = (await listSectors(me.org.id)).find((s) => s.slug === "ensinai");
  return !!sector && me.leadsSector(sector.id);
}

/** Nulo quando a consulta falha. */
export async function listCourses(org: string, program?: string): Promise<CourseRow[] | null> {
  const query = (await createClient()).from("courses").select(`${COLUMNS}, lessons(count), course_students(count)`).eq("organization_id", org);
  const { data, error } = await (program ? query.eq("program_id", program).order("program_position") : query.order("created_at", { ascending: false }));
  if (error) {
    console.error("cursos indisponíveis", error.code);
    return null;
  }
  type Row = Course & { lessons: { count: number }[]; course_students: { count: number }[] };
  return (data as unknown as Row[]).map((c) => ({ ...c, lessons: c.lessons[0]?.count ?? 0, students: c.course_students[0]?.count ?? 0 }));
}

export async function getCourse(id: string): Promise<Course | null> {
  const { data } = await (await createClient()).from("courses").select(COLUMNS).eq("id", id).maybeSingle();
  return data as Course | null;
}

export async function listLessons(course: string): Promise<Lesson[]> {
  const { data } = await (await createClient()).from("lessons").select("id, title, body, video_id, material_url, release_on, files:lesson_files(id, kind, name)").eq("course_id", course).order("position").order("created_at", { referencedTable: "files" });
  return (data ?? []) as Lesson[];
}

async function pages<T>(query: (from: number) => PromiseLike<{ data: unknown }>): Promise<T[]> {
  const all: T[] = [];
  for (let from = 0; ; from += 1000) {
    const rows = ((await query(from)).data ?? []) as T[];
    all.push(...rows);
    if (rows.length < 1000) return all; // o Supabase devolve até mil por vez
  }
}
const byName = (a: Student, b: Student) => a.full_name.localeCompare(b.full_name, "pt-BR");
const STUDENT = "student:students(id, full_name, phone, token, person_id)";

/** Os alunos em ordem alfabética, com quantas aulas deste curso cada um já marcou, a média e a situação. */
export async function listStudents(course: string): Promise<CourseStudent[]> {
  const supabase = await createClient();
  const [rows, views, results] = await Promise.all([
    pages<{ student: Student | null }>((from) => supabase.from("course_students").select(STUDENT).eq("course_id", course).order("student_id").range(from, from + 999)),
    pages<{ student_id: string }>((from) => supabase.from("lesson_views").select("student_id, lessons!inner(course_id)").eq("lessons.course_id", course).order("lesson_id").order("student_id").range(from, from + 999)),
    pages<{ student: string } & Result>((from) => supabase.rpc("course_results", { p_course: course }).order("student").range(from, from + 999)),
  ]);
  const seen = new Map<string, number>();
  for (const v of views) seen.set(v.student_id, (seen.get(v.student_id) ?? 0) + 1);
  const result = new Map(results.map((r) => [r.student, { average: r.average, status: r.status }]));
  return rows.flatMap((r) => (r.student ? [{ ...r.student, seen: seen.get(r.student.id) ?? 0, result: result.get(r.student.id) }] : [])).sort(byName);
}

export async function listAssessments(course: string): Promise<Assessment[]> {
  const { data } = await (await createClient()).from("assessments").select("id, title, max_grade, grades(student_id, grade, comment)").eq("course_id", course).order("created_at");
  type Row = { id: string; title: string; max_grade: number; grades: { student_id: string; grade: number; comment: string | null }[] };
  return ((data ?? []) as Row[]).map((a) => ({ ...a, max_grade: Number(a.max_grade), grades: Object.fromEntries(a.grades.map((g) => [g.student_id, { grade: Number(g.grade), comment: g.comment }])) }));
}

export async function listPrograms(org: string): Promise<(Program & { courses: number; students: number })[]> {
  const { data, error } = await (await createClient()).from("programs").select(`${PROGRAM_COLUMNS}, courses(count), program_students(count)`).eq("organization_id", org).order("created_at");
  if (error) console.error("formações indisponíveis", error.code);
  type Row = Program & { courses: { count: number }[]; program_students: { count: number }[] };
  return ((data ?? []) as unknown as Row[]).map((p) => ({ ...p, courses: p.courses[0]?.count ?? 0, students: p.program_students[0]?.count ?? 0 }));
}

export async function getProgram(id: string): Promise<Program | null> {
  const { data } = await (await createClient()).from("programs").select(PROGRAM_COLUMNS).eq("id", id).maybeSingle();
  return data as Program | null;
}

/** Os alunos da formação com o boletim: média e situação em cada disciplina publicada. */
export async function listProgramStudents(program: string): Promise<ProgramStudent[]> {
  const supabase = await createClient();
  const [rows, results] = await Promise.all([
    pages<{ student: Student | null }>((from) => supabase.from("program_students").select(STUDENT).eq("program_id", program).order("student_id").range(from, from + 999)),
    pages<{ student: string; course: string | null; final: Status } & Result>((from) => supabase.rpc("program_results", { p_program: program }).order("student").order("course").range(from, from + 999)),
  ]);
  const all = new Map(rows.flatMap((r) => (r.student ? [[r.student.id, { ...r.student, final: "cursando", courses: {} } as ProgramStudent] as const] : [])));
  for (const r of results) {
    const s = all.get(r.student);
    if (!s) continue;
    s.final = r.final;
    if (r.course) s.courses[r.course] = { average: r.average, status: r.status };
  }
  return [...all.values()].sort(byName);
}

/** As conversas com os alunos: primeiro as que esperam resposta, da mais antiga para a mais nova. Sem `course`, só as que esperam, de todos os cursos. */
export async function listThreads(org: string, course?: string): Promise<Thread[]> {
  const supabase = await createClient();
  type Row = { from_team: boolean; body: string; done: boolean; created_at: string; lesson: { id: string; title: string; course: { id: string; title: string } }; student: Thread["student"] };
  const base = () => {
    const q = supabase.from("lesson_messages").select("from_team, body, done, created_at, lesson:lessons!inner(id, title, course_id, course:courses!inner(id, title)), student:students!inner(id, full_name, phone, token)").eq("organization_id", org);
    return course ? q.eq("lesson.course_id", course) : q.eq("from_team", false).eq("done", false);
  };
  // As mais novas primeiro, até mil: conversa antiga não esconde pergunta nova.
  const { data, error } = await base().order("created_at", { ascending: false }).limit(1000);
  if (error) console.error("perguntas indisponíveis", error.code);
  const threads = new Map<string, Thread>();
  for (const m of ((data ?? []) as unknown as Row[]).reverse()) {
    const key = `${m.lesson.id} ${m.student.id}`;
    const t = threads.get(key) ?? { lesson: { id: m.lesson.id, title: m.lesson.title }, course: m.lesson.course, student: m.student, messages: [], waiting: false, unread: false };
    t.messages.push({ team: m.from_team, body: m.body, at: m.created_at });
    if (m.from_team) t.unread = !m.done;
    else if (!m.done) t.waiting = true;
    threads.set(key, t);
  }
  return [...threads.values()].sort((a, b) => Number(b.waiting) - Number(a.waiting));
}
