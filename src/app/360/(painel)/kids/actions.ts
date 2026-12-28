"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { after } from "next/server";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { env } from "@/lib/env";
import { friendlyError, type ActionState } from "@/lib/errors";
import { tellFamily } from "@/lib/kids-push";
import { createClient } from "@/lib/supabase/server";

const refresh = () => revalidatePath("/360", "layout");
const schema = z.object({
  id: z.uuid().optional(),
  name: z.string().trim().min(2, "Informe o nome da criança.").max(120),
  birth: z.iso.date("Confira a data de nascimento da criança."),
  care: z.string().trim().max(400, "Os cuidados passaram de 400 letras."),
  guardian: z.string().trim().min(2, "Informe o nome do responsável.").max(120),
  phone: z.string().max(20),
  pickup: z.string().trim().max(200, "Resuma quem pode buscar em até 200 letras."),
});

export async function saveKid(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = schema.safeParse(Object.fromEntries([...form].filter(([k]) => !k.startsWith("$"))));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const v = p.data;
  const { error } = await (await createClient()).rpc("save_kid", {
    p_id: v.id ?? null, p_org: me.org.id, p_name: v.name, p_birth: v.birth, p_care: v.care, p_guardian_name: v.guardian, p_guardian_phone: v.phone,
    p_pickup: v.pickup, p_photo_ok: form.get("photo") === "on", p_consent: form.get("consent") === "on",
  });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  if (v.id) return { ok: true, message: "Cadastro salvo." };
  redirect(`/360/kids?busca=${encodeURIComponent(v.name)}`);
}

export async function deleteKid(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const { error } = await (await createClient()).rpc("delete_kid", { p_id: z.uuid().parse(form.get("id")) });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  redirect("/360/kids");
}

export type Entry = { code: string; number: number; link: string };
/** Registra a entrada e devolve o que vai para a família: o código, que só aparece agora, o número do dia e o link. */
export async function checkInKid(kid: string): Promise<Entry | { error: string }> {
  await requireChurch();
  const id = z.uuid().safeParse(kid);
  if (!id.success) return { error: "Criança inválida." };
  const { data, error } = await (await createClient()).rpc("kid_enter", { p_kid: id.data });
  if (error) return { error: friendlyError(error) };
  const e = data as { id: string; code: string; number: number; family: string };
  after(() => tellFamily(e.id, "entrada"));
  refresh();
  return { code: e.code, number: e.number, link: `${env.churchUrl()}/familia/${e.family}` };
}

/** Chama o responsável no telão e, se ele ativou os avisos, no celular. */
export async function callFamily(checkin: string): Promise<{ sent: boolean } | { error: string }> {
  await requireChurch();
  const id = z.uuid().safeParse(checkin);
  if (!id.success) return { error: "Entrada inválida." };
  const { error } = await (await createClient()).rpc("kid_call", { p_id: id.data }); // confere a permissão
  if (error) return { error: friendlyError(error) };
  const sent = await tellFamily(id.data, "chamada");
  refresh();
  return { sent: sent > 0 };
}

export async function checkOutKid(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ id: z.uuid(), code: z.string().max(10), note: z.string().max(160, "Resuma em até 160 letras.") }).safeParse({ id: form.get("id"), code: form.get("code") ?? "", note: form.get("note") ?? "" });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).rpc("kid_check_out", { p_id: p.data.id, p_code: p.data.code, p_note: p.data.note });
  if (error) return { ok: false, message: friendlyError(error) };
  after(() => tellFamily(p.data.id, "saida"));
  refresh();
  return { ok: true, message: "" };
}
