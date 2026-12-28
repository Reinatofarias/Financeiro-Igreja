"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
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

/** Registra a entrada e devolve o código de retirada, que só aparece agora. */
export async function checkInKid(kid: string): Promise<{ code: string } | { error: string }> {
  await requireChurch();
  const id = z.uuid().safeParse(kid);
  if (!id.success) return { error: "Criança inválida." };
  const { data, error } = await (await createClient()).rpc("kid_check_in", { p_kid: id.data });
  if (error) return { error: friendlyError(error) };
  refresh();
  return { code: data as string };
}

export async function checkOutKid(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ id: z.uuid(), code: z.string().max(10), note: z.string().max(160, "Resuma em até 160 letras.") }).safeParse({ id: form.get("id"), code: form.get("code") ?? "", note: form.get("note") ?? "" });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).rpc("kid_check_out", { p_id: p.data.id, p_code: p.data.code, p_note: p.data.note });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return { ok: true, message: "" };
}
