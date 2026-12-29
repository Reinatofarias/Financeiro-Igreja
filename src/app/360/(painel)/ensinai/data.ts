import "server-only";
import { listSectors } from "../data";
import type { ChurchContext } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export type Course = { id: string; slug: string; title: string; description: string | null; teacher: string | null; published: boolean; enrollment: boolean; open_lessons: boolean };
export type Lesson = { id: string; title: string; body: string | null; video_id: string | null; material_url: string | null; release_on: string | null };
export type Student = { id: string; full_name: string; phone: string; token: string; seen: number };
export type Assessment = { id: string; title: string; max_grade: number; grades: Record<string, number> };
const COLUMNS = "id, slug, title, description, teacher, published, enrollment, open_lessons";

/** Quem cuida do Ensinai: a equipe do setor, administradores e o pastor presidente. Os cursos são da igreja toda. O banco confere de novo. */
export async function teaches(me: ChurchContext): Promise<boolean> {
  if (me.wholeChurch) return true;
  if (!me.grants.some((g) => g.level === "lider_setor")) return false;
  const sector = (await listSectors(me.org.id)).find((s) => s.slug === "ensinai");
  return !!sector && me.leadsSector(sector.id);
}

/** Nulo quando a consulta falha. */
export async function listCourses(org: string): Promise<(Course & { lessons: number; students: number })[] | null> {
  const { data, error } = await (await createClient()).from("courses").select(`${COLUMNS}, lessons(count), course_students(count)`).eq("organization_id", org).order("created_at", { ascending: false });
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
  const { data } = await (await createClient()).from("lessons").select("id, title, body, video_id, material_url, release_on").eq("course_id", course).order("position");
  return (data ?? []) as Lesson[];
}

/** Os alunos em ordem alfabética, com quantas aulas deste curso cada um já marcou. */
export async function listStudents(course: string): Promise<Student[]> {
  const supabase = await createClient();
  const page = async <T,>(query: (from: number) => PromiseLike<{ data: unknown }>): Promise<T[]> => {
    const all: T[] = [];
    for (let from = 0; ; from += 1000) {
      const rows = ((await query(from)).data ?? []) as T[];
      all.push(...rows);
      if (rows.length < 1000) return all; // o Supabase devolve até mil por vez
    }
  };
  const [rows, views] = await Promise.all([
    page<{ student: Omit<Student, "seen"> | null }>((from) => supabase.from("course_students").select("student:students(id, full_name, phone, token)").eq("course_id", course).order("student_id").range(from, from + 999)),
    page<{ student_id: string }>((from) => supabase.from("lesson_views").select("student_id, lessons!inner(course_id)").eq("lessons.course_id", course).order("lesson_id").order("student_id").range(from, from + 999)),
  ]);
  const seen = new Map<string, number>();
  for (const v of views) seen.set(v.student_id, (seen.get(v.student_id) ?? 0) + 1);
  return rows.flatMap((r) => (r.student ? [{ ...r.student, seen: seen.get(r.student.id) ?? 0 }] : [])).sort((a, b) => a.full_name.localeCompare(b.full_name, "pt-BR"));
}

export async function listAssessments(course: string): Promise<Assessment[]> {
  const { data } = await (await createClient()).from("assessments").select("id, title, max_grade, grades(student_id, grade)").eq("course_id", course).order("created_at");
  type Row = { id: string; title: string; max_grade: number; grades: { student_id: string; grade: number }[] };
  return ((data ?? []) as Row[]).map((a) => ({ ...a, max_grade: Number(a.max_grade), grades: Object.fromEntries(a.grades.map((g) => [g.student_id, Number(g.grade)])) }));
}
