"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { readableUnderWhite } from "@/lib/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { messageProblem, MESSAGES, type MessageKey } from "@/lib/messages";
import { NOTICE_KINDS } from "@/lib/notices";
import { createClient } from "@/lib/supabase/server";
import { TIMEZONES } from "@/lib/timezones";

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

const blank = (v: unknown) => (typeof v === "string" && v.trim() ? v.trim() : null);
const LOGO_TYPES: Record<string, string> = { "image/png": "png", "image/jpeg": "jpg", "image/webp": "webp" };
const churchSchema = z.object({
  name: z.string().trim().min(2, "Informe o nome da igreja.").max(160),
  legal_name: z.preprocess(blank, z.string().max(200).nullable()),
  document: z.preprocess((v) => String(v ?? "").replace(/\D/g, "") || null, z.string().length(14, "O CNPJ tem 14 números.").nullable()),
  phone: z.preprocess((v) => String(v ?? "").replace(/\D/g, "") || null, z.string().regex(/^\d{10,13}$/, "Confira o WhatsApp, com o DDD.").nullable()),
  address: z.preprocess(blank, z.string().max(200, "Resuma o endereço em até 200 letras.").nullable()),
  timezone: z.enum(TIMEZONES.map((t) => t.id) as [string, ...string[]], "Escolha o fuso horário."),
});

export async function saveChurch(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador muda as configurações." };
  const p = churchSchema.safeParse(Object.fromEntries(form));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).from("organizations").update(p.data).eq("id", me.org.id).select("id").single();
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/", "layout");
  return { ok: true, message: "Dados salvos." };
}

/** Logo e cor. Um logo novo vira outro arquivo, porque o bucket não deixa trocar nem apagar. */
export async function saveBrand(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador muda as configurações." };
  const patch: { brand_color: string | null; logo_path?: string | null } = { brand_color: null };
  if (form.get("default_color") !== "on") {
    const color = z.string().toLowerCase().regex(/^#[0-9a-f]{6}$/).safeParse(form.get("color"));
    if (!color.success) return { ok: false, message: "Escolha a cor." };
    if (!readableUnderWhite(color.data)) return { ok: false, message: "Esta cor é clara demais: o texto branco dos botões não apareceria. Escolha um tom mais escuro." };
    patch.brand_color = color.data;
  }
  const supabase = await createClient();
  const file = form.get("logo");
  if (file instanceof File && file.size) {
    const ext = LOGO_TYPES[file.type];
    if (!ext) return { ok: false, message: "Envie o logo em PNG, JPG ou WebP." };
    if (file.size > 900_000) return { ok: false, message: "O logo precisa ter menos de 900 KB." };
    const path = `${me.org.id}/logo-${crypto.randomUUID()}.${ext}`;
    const { error } = await supabase.storage.from("identidade").upload(path, file, { contentType: file.type });
    if (error) return { ok: false, message: "Não foi possível enviar o logo. Tente de novo." };
    patch.logo_path = path;
  } else if (form.get("default_logo") === "on") patch.logo_path = null;
  const { error } = await supabase.from("organizations").update(patch).eq("id", me.org.id).select("id").single();
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/", "layout");
  return { ok: true, message: "Logo e cor salvos." };
}

/** Guarda só o que foi mudado. Texto igual ao padrão, ou em branco, volta a seguir o padrão. */
export async function saveMessage(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador muda as configurações." };
  const key = z.enum(Object.keys(MESSAGES) as [MessageKey, ...MessageKey[]]).safeParse(form.get("key"));
  if (!key.success) return { ok: false, message: "Mensagem inválida." };
  const text = String(form.get("text") ?? "").replace(/\r\n/g, "\n").trim();
  const problem = text && messageProblem(key.data, text);
  if (problem) return { ok: false, message: problem };
  const supabase = await createClient();
  const { data, error: failed } = await supabase.from("organizations").select("messages").eq("id", me.org.id).single();
  if (failed) return { ok: false, message: friendlyError(failed) };
  const messages = { ...(data.messages as Record<string, string>) };
  if (!text || text === MESSAGES[key.data].text) delete messages[key.data];
  else messages[key.data] = text;
  const { error } = await supabase.from("organizations").update({ messages }).eq("id", me.org.id).select("id").single();
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: messages[key.data] ? "Mensagem salva." : "Voltou ao texto padrão." };
}
