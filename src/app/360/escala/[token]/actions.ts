"use server";

import { revalidatePath } from "next/cache";
import { after } from "next/server";
import { z } from "zod";
import { friendlyError, type ActionState } from "@/lib/errors";
import { sendPush, type Device } from "@/lib/push";
import { refusalText, swapText } from "@/lib/roster";
import { createAdminClient } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

// Sem login: quem tem o link responde por aquela escala. O banco confere o código e se ainda está aberta.
const token = z.uuid();
const INVALID: ActionState = { ok: false, message: "Este link não é válido. Peça outro ao líder do setor." };

export async function answer(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ token, can: z.enum(["sim", "nao"]), note: z.string().max(200).default("") }).safeParse({ token: form.get("token"), can: form.get("can"), note: form.get("note") ?? undefined });
  if (!p.success) return INVALID;
  const supabase = await createClient();
  const { data: before } = await supabase.rpc("roster_by_token", { p_token: p.data.token });
  const { error } = await supabase.rpc("answer_roster", { p_token: p.data.token, p_can: p.data.can === "sim", p_note: p.data.note });
  if (error) return { ok: false, message: friendlyError(error) };
  if (p.data.can === "nao" && before?.status !== "recusado") after(() => tellLeaders(p.data.token, refusalText));
  revalidatePath(`/360/escala/${p.data.token}`);
  return { ok: true, message: "" };
}

/** Quem não pode ir indica alguém do setor. O líder aprova na tela da escala. */
export async function suggest(_: ActionState, form: FormData): Promise<ActionState> {
  const p = z.object({ token, person: z.uuid() }).safeParse({ token: form.get("token"), person: form.get("person") });
  if (!p.success) return { ok: false, message: "Escolha uma pessoa." };
  const { error } = await createAdminClient().rpc("suggest_substitute", { p_token: p.data.token, p_person: p.data.person });
  if (error) return { ok: false, message: friendlyError(error) };
  after(() => tellLeaders(p.data.token, swapText));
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

// Sem o nome da pessoa: o aviso aparece com o celular bloqueado.
async function tellLeaders(link: string, text: typeof refusalText) {
  try {
    const { data, error } = await createAdminClient().rpc("roster_leader_devices", { p_token: link });
    if (error) throw new Error(error.code);
    const rows = data as (Device & { roster_id: string; sector: string; role: string; on_date: string })[];
    await sendPush(rows.map(({ endpoint, p256dh, auth, ...r }) => ({ device: { endpoint, p256dh, auth }, message: text(r) })));
  } catch (e) {
    console.error("escala: aviso ao líder não enviado", (e as Error).message);
  }
}
