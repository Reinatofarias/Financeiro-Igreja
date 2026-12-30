"use server";

import { revalidatePath } from "next/cache";
import { after } from "next/server";
import { z } from "zod";
import { notifyTeachers } from "@/lib/ensinai-notices";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createAdminClient } from "@/lib/supabase/admin";

// Sem login: o link pessoal é a chave, e o banco confere se a aula ou o curso está aberto para ele.
async function call(fn: string, args: Record<string, unknown>, token: string): Promise<ActionState> {
  const { error } = await createAdminClient().rpc(fn, args);
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath(`/360/aluno/${token}`, "layout");
  return { ok: true, message: "" };
}

export async function markLesson(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ token: z.uuid(), lesson: z.uuid(), seen: z.enum(["sim", "nao"]) }).safeParse({ token: form.get("token"), lesson: form.get("lesson"), seen: form.get("seen") });
  if (!p.success) return { ok: false, message: "Não foi possível marcar a aula." };
  return call("mark_lesson", { p_token: p.data.token, p_lesson: p.data.lesson, p_seen: p.data.seen === "sim" }, p.data.token);
}

export async function joinCourse(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ token: z.uuid(), slug: z.string().max(80) }).safeParse({ token: form.get("token"), slug: form.get("slug") });
  if (!p.success) return { ok: false, message: "Não foi possível fazer a inscrição." };
  return call(form.get("program") === "sim" ? "student_join_program" : "student_enroll", { p_token: p.data.token, p_slug: p.data.slug }, p.data.token);
}

export async function askTeacher(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ token: z.uuid(), lesson: z.uuid(), body: z.string().trim().min(1, "Escreva a mensagem.").max(3000, "A mensagem passou de 3.000 letras.") })
    .safeParse({ token: form.get("token"), lesson: form.get("lesson"), body: form.get("body") });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const state = await call("ask_teacher", { p_token: p.data.token, p_lesson: p.data.lesson, p_body: p.data.body }, p.data.token);
  if (!state?.ok) return state;
  // Sem o nome do aluno: o aviso aparece na tela bloqueada.
  after(() => notifyTeachers("ensinai_pergunta", { title: "Mensagem de aluno no Ensinai", body: "Abra para ler e responder.", url: "/360/ensinai" }));
  return { ok: true, message: "Mensagem enviada. A resposta aparece aqui." };
}

/** Marca como lidas as respostas da aula que o aluno abriu. */
export async function readAnswers(token: string, lesson: string): Promise<void> {
  const p = z.object({ token: z.uuid(), lesson: z.uuid() }).safeParse({ token, lesson });
  if (p.success) await call("read_answers", { p_token: p.data.token, p_lesson: p.data.lesson }, p.data.token);
}
