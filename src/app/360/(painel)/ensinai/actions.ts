"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { parseGrade, youtubeId } from "@/lib/courses";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const optionalId = z.uuid().optional();
const fields = (form: FormData) => Object.fromEntries([...form].filter(([k]) => !k.startsWith("$")));

/** Chama a função do banco, que confere a permissão, e atualiza as telas. */
async function call(fn: string, args: Record<string, unknown>, done = ""): Promise<{ state: ActionState; data: unknown }> {
  await requireChurch();
  const { data, error } = await (await createClient()).rpc(fn, args);
  if (error) return { state: { ok: false, message: friendlyError(error) }, data: null };
  revalidatePath("/360", "layout");
  return { state: { ok: true, message: done }, data };
}

const course = z.object({
  id: optionalId,
  title: z.string().trim().min(2, "Informe o nome do curso.").max(100, "O nome ficou longo demais."),
  description: z.string().trim().max(3000, "A descrição passou de 3.000 letras."),
  teacher: z.string().trim().max(120, "O nome de quem ensina ficou longo demais."),
});

export async function saveCourse(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = course.safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { state, data } = await call("save_course", {
    p_id: p.data.id ?? null, p_org: me.org.id, p_title: p.data.title, p_description: p.data.description, p_teacher: p.data.teacher,
    p_enrollment: form.get("enrollment") === "on", p_open_lessons: form.get("open") === "on",
  });
  if (!state?.ok) return state;
  redirect(`/360/ensinai/${data}`);
}

export async function publishCourse(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("publish_course", { p_id: z.uuid().parse(form.get("id")), p_published: form.get("published") === "sim" })).state;
}

export async function deleteCourse(_: ActionState, form: FormData): Promise<ActionState> {
  const { state } = await call("delete_course", { p_id: z.uuid().parse(form.get("id")) });
  if (!state?.ok) return state;
  redirect("/360/ensinai");
}

const lesson = z.object({
  id: optionalId,
  course: z.uuid(),
  title: z.string().trim().min(2, "Informe o nome da aula.").max(120, "O nome ficou longo demais."),
  video: z.string().trim().max(500).transform((v, ctx) => {
    const id = v ? youtubeId(v) : null;
    if (v && !id) ctx.addIssue({ code: "custom", message: "Cole o link de um vídeo do YouTube." });
    return id;
  }),
  material: z.string().trim().max(1000, "O link do material ficou longo demais.").refine((v) => !v || (/^https:\/\//.test(v) && URL.canParse(v)), "O link do material precisa começar com https://"),
  body: z.string().trim().max(5000, "O texto passou de 5.000 letras."),
  release: z.union([z.literal(""), z.iso.date("Confira o dia em que a aula abre.")]),
});

export async function saveLesson(_: ActionState, form: FormData): Promise<ActionState> {
  const p = lesson.safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const v = p.data;
  return (await call("save_lesson", {
    p_id: v.id ?? null, p_course: v.course, p_title: v.title, p_body: v.body, p_video: v.video, p_material: v.material, p_release: v.release || null,
  }, v.id ? "Aula salva." : `Aula "${v.title}" adicionada.`)).state;
}

export async function moveLesson(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("move_lesson", { p_id: z.uuid().parse(form.get("id")), p_up: form.get("to") === "up" })).state;
}

export async function deleteLesson(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("delete_lesson", { p_id: z.uuid().parse(form.get("id")) })).state;
}

export async function addStudent(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ course: z.uuid(), name: z.string().trim().min(2, "Informe o nome do aluno.").max(120), phone: z.string().max(20) }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  return (await call("add_student", { p_course: p.data.course, p_name: p.data.name, p_phone: p.data.phone, p_consent: form.get("consent") === "on" },
    `${p.data.name} está no curso. Mande o link pelo botão do WhatsApp.`)).state;
}

export async function removeStudent(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("remove_student", { p_course: z.uuid().parse(form.get("course")), p_student: z.uuid().parse(form.get("student")) })).state;
}

export async function renewLink(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("renew_student_link", { p_student: z.uuid().parse(form.get("student")) }, "Link trocado. Mande o novo pelo WhatsApp.")).state;
}

export async function saveAssessment(_: ActionState, form: FormData): Promise<ActionState> {
  const max = parseGrade(String(form.get("max") ?? ""));
  if (!max) return { ok: false, message: "Confira a nota máxima." };
  const p = z.object({ course: z.uuid(), title: z.string().trim().min(2, "Informe o nome da avaliação.").max(100, "O nome ficou longo demais.") }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  return (await call("save_assessment", { p_id: null, p_course: p.data.course, p_title: p.data.title, p_max: max }, `"${p.data.title}" criada. Já pode lançar as notas.`)).state;
}

export async function deleteAssessment(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("delete_assessment", { p_id: z.uuid().parse(form.get("id")) })).state;
}

/** Um campo "g:<aluno>" para cada aluno. Em branco apaga a nota. */
export async function saveGrades(_: ActionState, form: FormData): Promise<ActionState> {
  const grades: { student: string; grade: number | null }[] = [];
  for (const [key, value] of form) {
    if (!key.startsWith("g:")) continue;
    const grade = parseGrade(String(value));
    if (grade === undefined) return { ok: false, message: `"${String(value).slice(0, 20)}" não é uma nota. Use números, como 8 ou 8,5.` };
    grades.push({ student: z.uuid().parse(key.slice(2)), grade });
  }
  return (await call("save_grades", { p_assessment: z.uuid().parse(form.get("id")), p_grades: grades }, "Notas salvas.")).state;
}
