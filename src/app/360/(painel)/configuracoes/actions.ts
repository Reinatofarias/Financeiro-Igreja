"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { NOTICE_KINDS } from "@/lib/notices";
import { createClient } from "@/lib/supabase/server";

const type = z.enum(["setor", "arca"]);
const groupSchema = z.object({
  type,
  id: z.uuid().optional(),
  name: z.string().trim().min(2, "Informe o nome.").max(80),
  description: z.string().trim().max(200).optional(),
  color: z.string().toLowerCase().regex(/^#[0-9a-f]{6}$/, "Escolha a cor.").optional(),
});

export async function saveGroup(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador muda as configurações." };
  const p = groupSchema.safeParse(Object.fromEntries([...form].filter(([k]) => !k.startsWith("$"))));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).rpc("save_group", {
    p_org: me.org.id,
    p_type: p.data.type,
    p_id: p.data.id ?? null,
    p_name: p.data.name,
    p_description: p.data.description ?? null,
    p_color: p.data.color ?? null,
    p_for_leaders: form.get("for_leaders") === "on",
  });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: p.data.id ? "Salvo." : `Pronto, ${p.data.name} já está na lista. Agora defina quem lidera.` };
}

export async function setGroupActive(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador muda as configurações." };
  const p = z.object({ type, id: z.uuid(), active: z.enum(["sim", "nao"]) }).safeParse({ type: form.get("type"), id: form.get("id"), active: form.get("active") });
  if (!p.success) return { ok: false, message: "Cadastro inválido." };
  const { error } = await (await createClient()).rpc("set_group_active", { p_org: me.org.id, p_type: p.data.type, p_id: p.data.id, p_active: p.data.active === "sim" });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: p.data.active === "sim" ? "Reativado." : "Desativado. O histórico continua guardado." };
}

export async function setNotice(kind: string, on: boolean): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador muda as configurações." };
  const p = z.object({ kind: z.enum(NOTICE_KINDS as [string, ...string[]]), on: z.boolean() }).safeParse({ kind, on });
  if (!p.success) return { ok: false, message: "Aviso inválido." };
  const { error } = await (await createClient()).rpc("set_notice", { p_org: me.org.id, p_kind: p.data.kind, p_on: p.data.on });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360/configuracoes/avisos");
  return null;
}
