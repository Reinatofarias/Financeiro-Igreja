"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

// Sem login: quem tem o link responde por aquela escala. O banco confere o código e se ainda está aberta.
const token = z.uuid();
const INVALID: ActionState = { ok: false, message: "Este link não é válido. Peça outro ao líder do setor." };

export async function answer(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ token, can: z.enum(["sim", "nao"]), note: z.string().max(200).default("") }).safeParse({ token: form.get("token"), can: form.get("can"), note: form.get("note") ?? undefined });
  if (!p.success) return INVALID;
  const { error } = await (await createClient()).rpc("answer_roster", { p_token: p.data.token, p_can: p.data.can === "sim", p_note: p.data.note });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath(`/360/escala/${p.data.token}`);
  return { ok: true, message: "" };
}

export async function setUnavailable(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ token, date: z.iso.date(), on: z.enum(["sim", "nao"]) }).safeParse({ token: form.get("token"), date: form.get("date"), on: form.get("on") });
  if (!p.success) return { ok: false, message: "Escolha uma data." };
  const { error } = await (await createClient()).rpc("set_unavailable", { p_token: p.data.token, p_date: p.data.date, p_on: p.data.on === "sim" });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath(`/360/escala/${p.data.token}`);
  return null;
}
