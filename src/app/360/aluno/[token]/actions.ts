"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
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
  return call("student_enroll", { p_token: p.data.token, p_slug: p.data.slug }, p.data.token);
}
