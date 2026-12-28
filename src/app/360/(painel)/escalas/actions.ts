"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { parseSongs } from "@/lib/roster";
import { createClient } from "@/lib/supabase/server";

const refresh = () => revalidatePath("/360", "layout");
const fields = (form: FormData) => Object.fromEntries([...form].filter(([k]) => !k.startsWith("$")));
const DENIED: ActionState = { ok: false, message: "Você não cuida desta escala." };

const rosterSchema = z.object({
  title: z.string().trim().min(2, "Informe o nome do culto ou evento.").max(80),
  date: z.iso.date("Escolha a data."),
  time: z.string().regex(/^\d{2}:\d{2}(:\d{2})?$/, "Informe o horário."),
  notes: z.string().trim().max(1000, "O recado passou de 1.000 letras."),
  songs: z.string().max(12000).default(""),
});

export async function createRoster(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = rosterSchema.extend({ sector: z.uuid("Escolha o setor."), copy: z.uuid().optional() }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { data, error } = await (await createClient()).rpc("create_roster", {
    p_sector: p.data.sector,
    p_title: p.data.title,
    p_date: p.data.date,
    p_time: p.data.time,
    p_notes: p.data.notes,
    p_songs: parseSongs(p.data.songs),
    p_copy: p.data.copy ?? null,
  });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  redirect(`/360/escalas/${data}`);
}

export async function updateRoster(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = rosterSchema.extend({ id: z.uuid() }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { data, error } = await (await createClient())
    .from("rosters")
    .update({ title: p.data.title, on_date: p.data.date, starts_at: p.data.time, notes: p.data.notes || null, songs: parseSongs(p.data.songs) })
    .eq("id", p.data.id)
    .select("id");
  if (error) return { ok: false, message: friendlyError(error) };
  if (!data.length) return DENIED;
  refresh();
  return { ok: true, message: "Escala salva." };
}

export async function deleteRoster(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return DENIED;
  const { data, error } = await (await createClient()).from("rosters").delete().eq("id", id.data).select("id");
  if (error) return { ok: false, message: friendlyError(error) };
  if (!data.length) return DENIED;
  refresh();
  redirect("/360/escalas");
}

export async function assignPerson(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ roster: z.uuid(), role: z.uuid(), person: z.uuid("Escolha uma pessoa.") }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: "Escolha uma pessoa." };
  const { error } = await (await createClient()).rpc("assign_roster", { p_roster: p.data.roster, p_role: p.data.role, p_person: p.data.person });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return null;
}

export async function unassignPerson(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return DENIED;
  const { data, error } = await (await createClient()).from("roster_people").delete().eq("id", id.data).select("id");
  if (error || !data.length) return error ? { ok: false, message: friendlyError(error) } : DENIED;
  refresh();
  return null;
}

/** A pessoa indicada entra na mesma função. O líder manda o link dela em seguida. */
export async function approveSwap(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return DENIED;
  const { error } = await (await createClient()).rpc("approve_substitute", { p_id: id.data });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return null;
}

/** Chamada quando o líder abre o WhatsApp com a mensagem pronta. */
export async function markSent(ids: string[]): Promise<void> {
  await requireChurch();
  const p = z.array(z.uuid()).min(1).max(20).safeParse(ids);
  if (!p.success) return;
  await (await createClient()).from("roster_people").update({ sent_at: new Date().toISOString() }).in("id", p.data);
  refresh();
}

export async function addDutyRole(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = z.object({ sector: z.uuid(), name: z.string().trim().min(2, "Informe o nome da função.").max(40) }).safeParse(fields(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const supabase = await createClient();
  // Função retirada antes volta a valer, em vez de dar nome repetido.
  const { data: roles } = await supabase.from("duty_roles").select("id, name, sort").eq("sector_id", p.data.sector);
  const old = roles?.find((r) => r.name.toLowerCase() === p.data.name.toLowerCase());
  const { error } = old
    ? await supabase.from("duty_roles").update({ is_active: true, name: p.data.name }).eq("id", old.id)
    : await supabase.from("duty_roles").insert({ organization_id: me.org.id, sector_id: p.data.sector, name: p.data.name, sort: Math.max(0, ...(roles ?? []).map((r) => r.sort)) + 1 });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return { ok: true, message: "Função adicionada." };
}

export async function removeDutyRole(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return DENIED;
  const { data, error } = await (await createClient()).from("duty_roles").update({ is_active: false }).eq("id", id.data).select("id");
  if (error || !data.length) return error ? { ok: false, message: friendlyError(error) } : DENIED;
  refresh();
  return null;
}
