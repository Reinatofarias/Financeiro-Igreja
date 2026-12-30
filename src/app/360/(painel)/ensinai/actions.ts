"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { checkFile, fileTitle, parseGrade, youtubeId } from "@/lib/courses";
import { createAdminClient } from "@/lib/supabase/admin";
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
  program: z.union([z.literal(""), z.uuid()]).default(""),
  passing: z.string().transform((v, ctx) => {
    const n = parseGrade(v);
    if (n === undefined || (n !== null && n > 10)) ctx.addIssue({ code: "custom", message: "A média mínima vai de 0 a 10, como 7 ou 7,5." });
    return n ?? null;
  }),
});

export async function saveCourse(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = course.safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { state, data } = await call("save_course", {
    p_id: p.data.id ?? null, p_org: me.org.id, p_title: p.data.title, p_description: p.data.description, p_teacher: p.data.teacher,
    p_enrollment: form.get("enrollment") === "on", p_open_lessons: form.get("open") === "on",
    p_program: p.data.program || null, p_passing: p.data.passing, p_finished: form.get("finished") === "on",
  });
  if (!state?.ok) return state;
  redirect(`/360/ensinai/${data}`);
}

export async function publishCourse(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("publish_course", { p_id: z.uuid().parse(form.get("id")), p_published: form.get("published") === "sim" })).state;
}

export async function deleteCourse(_: ActionState, form: FormData): Promise<ActionState> {
  const id = z.uuid().parse(form.get("id"));
  const supabase = await createClient();
  const [{ data: files }, { data: course }] = await Promise.all([
    supabase.from("lesson_files").select("path, lessons!inner(course_id)").eq("lessons.course_id", id),
    supabase.from("courses").select("program_id").eq("id", id).maybeSingle(),
  ]);
  const { state } = await call("delete_course", { p_id: id });
  if (!state?.ok) return state;
  await dropFiles((files ?? []).map((f) => f.path as string));
  redirect(course?.program_id ? `/360/ensinai/formacao/${course.program_id}` : "/360/ensinai");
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
  if (!v.body && !v.video && !v.material && form.get("files") !== "sim") return { ok: false, message: "Coloque o vídeo, o texto ou um arquivo da aula." };
  const { state, data } = await call("save_lesson", {
    p_id: v.id ?? null, p_course: v.course, p_title: v.title, p_body: v.body, p_video: v.video, p_material: v.material, p_release: v.release || null,
  }, v.id ? "Aula salva." : `Aula "${v.title}" adicionada.`);
  return state?.ok ? { ...state, id: String(data) } : state;
}

/** Apaga do armazenamento o que saiu do banco. Se falhar, sobra um arquivo que ninguém acessa. */
async function dropFiles(paths: string[]) {
  if (!paths.length) return;
  const { error } = await createAdminClient().storage.from("aulas").remove(paths);
  if (error) console.error("arquivos da aula não apagados", error.message);
}

const fileSchema = z.object({ lesson: z.uuid(), name: z.string().min(1).max(300), size: z.number().int() });

/** Prepara o envio: o arquivo vai do navegador direto para o armazenamento, porque a Vercel não aceita arquivo grande. */
export async function startUpload(input: unknown): Promise<{ url: string; path: string; type: string } | { problem: string }> {
  const me = await requireChurch();
  const p = fileSchema.safeParse(input);
  if (!p.success) return { problem: "Não foi possível enviar o arquivo." };
  const file = checkFile(p.data.name, p.data.size);
  if ("problem" in file) return file;
  const path = `${me.org.id}/${p.data.lesson}/${crypto.randomUUID()}.${file.ext}`;
  const { data, error } = await (await createClient()).storage.from("aulas").createSignedUploadUrl(path); // o RLS só deixa a equipe do Ensinai
  if (error) return { problem: "Não foi possível enviar o arquivo. Tente de novo." };
  return { url: data.signedUrl, path, type: file.type };
}

export async function finishUpload(input: unknown): Promise<ActionState> {
  const p = z.object({ lesson: z.uuid(), path: z.string().max(200), name: z.string().max(300) }).safeParse(input);
  if (!p.success) return { ok: false, message: "Não foi possível guardar o arquivo." };
  return (await call("add_lesson_file", { p_lesson: p.data.lesson, p_path: p.data.path, p_name: fileTitle(p.data.name) })).state;
}

export async function deleteFile(_: ActionState, form: FormData): Promise<ActionState> {
  const { state, data } = await call("delete_lesson_file", { p_id: z.uuid().parse(form.get("id")) });
  if (state?.ok && data) await dropFiles([String(data)]);
  return state;
}

export async function moveLesson(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("move_lesson", { p_id: z.uuid().parse(form.get("id")), p_up: form.get("to") === "up" })).state;
}

export async function deleteLesson(_: ActionState, form: FormData): Promise<ActionState> {
  const id = z.uuid().parse(form.get("id"));
  const { data: files } = await (await createClient()).from("lesson_files").select("path").eq("lesson_id", id);
  const { state } = await call("delete_lesson", { p_id: id });
  if (state?.ok) await dropFiles((files ?? []).map((f) => f.path as string));
  return state;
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

/** Um campo "g:<aluno>" e um "c:<aluno>" (comentário) para cada aluno. Nota em branco apaga a nota. */
export async function saveGrades(_: ActionState, form: FormData): Promise<ActionState> {
  const grades: { student: string; grade: number | null; comment: string }[] = [];
  for (const [key, value] of form) {
    if (!key.startsWith("g:")) continue;
    const grade = parseGrade(String(value));
    if (grade === undefined) return { ok: false, message: `"${String(value).slice(0, 20)}" não é uma nota. Use números, como 8 ou 8,5.` };
    const student = z.uuid().parse(key.slice(2));
    grades.push({ student, grade, comment: String(form.get(`c:${student}`) ?? "") });
  }
  return (await call("save_grades", { p_assessment: z.uuid().parse(form.get("id")), p_grades: grades }, "Notas salvas.")).state;
}

export async function linkStudent(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ student: z.uuid(), person: z.union([z.literal(""), z.uuid()]) }).parse(fields(form));
  return (await call("link_student", { p_student: p.student, p_person: p.person || null })).state;
}

const threadSchema = z.object({ lesson: z.uuid(), student: z.uuid() });

export async function answerStudent(_: ActionState, form: FormData): Promise<ActionState> {
  const p = threadSchema.extend({ body: z.string().trim().min(1, "Escreva a resposta.").max(3000, "A resposta passou de 3.000 letras.") }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  return (await call("answer_student", { p_lesson: p.data.lesson, p_student: p.data.student, p_body: p.data.body }, "Resposta enviada para o portal do aluno.")).state;
}

export async function dismissQuestion(_: ActionState, form: FormData): Promise<ActionState> {
  const p = threadSchema.parse(fields(form));
  return (await call("dismiss_question", { p_lesson: p.lesson, p_student: p.student })).state;
}

const program = z.object({
  id: optionalId,
  title: z.string().trim().min(2, "Informe o nome da formação.").max(100, "O nome ficou longo demais."),
  description: z.string().trim().max(3000, "A descrição passou de 3.000 letras."),
});

export async function saveProgram(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = program.safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { state, data } = await call("save_program", {
    p_id: p.data.id ?? null, p_org: me.org.id, p_title: p.data.title, p_description: p.data.description, p_enrollment: form.get("enrollment") === "on",
  });
  if (!state?.ok) return state;
  redirect(`/360/ensinai/formacao/${data}`);
}

export async function publishProgram(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("publish_program", { p_id: z.uuid().parse(form.get("id")), p_published: form.get("published") === "sim" })).state;
}

export async function deleteProgram(_: ActionState, form: FormData): Promise<ActionState> {
  const { state } = await call("delete_program", { p_id: z.uuid().parse(form.get("id")) });
  if (!state?.ok) return state;
  redirect("/360/ensinai");
}

export async function moveDiscipline(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("move_discipline", { p_id: z.uuid().parse(form.get("id")), p_up: form.get("to") === "up" })).state;
}

export async function addProgramStudent(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ program: z.uuid(), name: z.string().trim().min(2, "Informe o nome do aluno.").max(120), phone: z.string().max(20) }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  return (await call("add_program_student", { p_program: p.data.program, p_name: p.data.name, p_phone: p.data.phone, p_consent: form.get("consent") === "on" },
    `${p.data.name} está na formação e em todas as disciplinas. Mande o link pelo botão do WhatsApp.`)).state;
}

export async function removeProgramStudent(_: ActionState, form: FormData): Promise<ActionState> {
  return (await call("remove_program_student", { p_program: z.uuid().parse(form.get("program")), p_student: z.uuid().parse(form.get("student")) })).state;
}
