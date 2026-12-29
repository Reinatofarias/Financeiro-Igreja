"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const DENIED: ActionState = { ok: false, message: "Só o administrador cuida das unidades." };

export async function saveUnit(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return DENIED;
  const p = z.object({ id: z.uuid().optional(), name: z.string().trim().min(2, "Informe o nome da unidade.").max(120) }).safeParse({ id: form.get("id") ?? undefined, name: form.get("name") });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).rpc("save_unit", { p_org: me.org.id, p_id: p.data.id ?? null, p_name: p.data.name, p_copy: form.get("copy") === "on" });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: p.data.id ? "Salvo." : `Pronto, ${p.data.name} foi criada. Agora escolha o pastor local em Usuários.` };
}

export async function setUnitActive(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return DENIED;
  const p = z.object({ id: z.uuid(), active: z.enum(["sim", "nao"]) }).safeParse({ id: form.get("id"), active: form.get("active") });
  if (!p.success) return { ok: false, message: "Unidade inválida." };
  const { error } = await (await createClient()).rpc("set_unit_active", { p_org: me.org.id, p_id: p.data.id, p_active: p.data.active === "sim" });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: "" };
}

export async function moveUnit(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return DENIED;
  const p = z.object({ type: z.enum(["pessoa", "arca", "setor"]), id: z.uuid(), unit: z.uuid("Escolha a unidade.") }).safeParse({ type: form.get("type"), id: form.get("id"), unit: form.get("unit") });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).rpc("move_unit", { p_org: me.org.id, p_type: p.data.type, p_id: p.data.id, p_unit: p.data.unit });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: "Unidade trocada." };
}
