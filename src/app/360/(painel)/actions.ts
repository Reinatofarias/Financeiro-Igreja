"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import type { Leader } from "./data";
import { requireChurch } from "@/lib/auth/church";
import { createLogin, emailAccess, resetLogin } from "@/lib/auth/new-login";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const refresh = () => revalidatePath("/360", "layout");
const optional = (max: number) => z.string().trim().max(max).optional();
const phone = z.string().trim().max(20).refine((v) => !v || /^\d{10,13}$/.test(v.replace(/\D/g, "")), "Informe o telefone com DDD, como (81) 98888-1234.");

const personSchema = z.object({
  id: z.uuid().optional(),
  name: z.string().trim().min(2, "Informe o nome.").max(120),
  phone,
  email: z.union([z.literal(""), z.string().trim().toLowerCase().email("E-mail inválido.")]),
  birth: z.union([z.literal(""), z.iso.date("Data de nascimento inválida.")]),
  kind: z.enum(["membro", "congregado", "visitante"]),
  guardian_name: optional(120),
  guardian_phone: phone,
  sector: z.uuid().optional(),
  ark: z.uuid().optional(),
});

export async function savePerson(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const parsed = personSchema.safeParse(Object.fromEntries([...form].filter(([k]) => !k.startsWith("$"))));
  if (!parsed.success) return { ok: false, message: parsed.error.issues[0].message };
  const p = parsed.data;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("save_person", {
    p_org: me.org.id,
    p_id: p.id ?? null,
    p_name: p.name,
    p_phone: p.phone,
    p_email: p.email,
    p_birth: p.birth || null,
    p_kind: p.kind,
    p_guardian_name: p.guardian_name ?? null,
    p_guardian_phone: p.guardian_phone,
    p_consent: form.get("consent") === "on",
    p_active: form.get("inactive") !== "on",
    p_sector: p.sector ?? null,
    p_ark: p.ark ?? null,
  });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  if (p.id) return { ok: true, message: "Cadastro salvo." };
  const back = z.string().regex(/^\/360\/(setores|arcas)\/[a-z0-9-]+$/).safeParse(form.get("back"));
  redirect(back.success ? back.data : `/360/pessoas/${data}`);
}

export async function deletePerson(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return { ok: false, message: "Pessoa inválida." };
  const supabase = await createClient();
  const { data, error } = await supabase.from("people").delete().eq("id", id.data).select("id");
  if (error) return { ok: false, message: friendlyError(error) };
  if (!data.length) return { ok: false, message: "Quem tem login não pode ser excluído. Retire os acessos em Usuários e marque o cadastro como inativo." };
  refresh();
  redirect("/360/pessoas");
}

export type FoundPerson = { id: string; full_name: string; phone_end: string | null };

export async function findPeople(query: string): Promise<FoundPerson[]> {
  const me = await requireChurch();
  if (typeof query !== "string" || query.trim().length < 3) return [];
  const supabase = await createClient();
  const { data } = await supabase.rpc("find_people", { p_org: me.org.id, p_query: query.slice(0, 60) });
  return (data ?? []) as FoundPerson[];
}

const groupSchema = z.object({ person: z.uuid(), sector: z.uuid().optional(), ark: z.uuid().optional() }).refine((v) => !!v.sector !== !!v.ark);

export async function addToGroup(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = groupSchema.safeParse({ person: form.get("person"), sector: form.get("sector") ?? undefined, ark: form.get("ark") ?? undefined });
  if (!p.success) return { ok: false, message: "Escolha uma pessoa." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("add_to_group", { p_person: p.data.person, p_sector: p.data.sector ?? null, p_ark: p.data.ark ?? null });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return { ok: true, message: "Pessoa adicionada." };
}

export async function removeFromGroup(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = groupSchema.safeParse({ person: form.get("person"), sector: form.get("sector") ?? undefined, ark: form.get("ark") ?? undefined });
  if (!p.success) return { ok: false, message: "Dados inválidos." };
  const supabase = await createClient();
  const { data, error } = p.data.sector
    ? await supabase.from("sector_people").delete().eq("sector_id", p.data.sector).eq("person_id", p.data.person).select("id")
    : await supabase.from("ark_people").delete().eq("ark_id", p.data.ark!).eq("person_id", p.data.person).select("id");
  if (error || !data.length) return { ok: false, message: error ? friendlyError(error) : "Você não cuida deste grupo." };
  refresh();
  return { ok: true, message: "Pessoa retirada." };
}

export async function updateArk(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z
    .object({
      id: z.uuid(),
      address: z.string().trim().max(200),
      complement: z.string().trim().max(120),
      weekday: z.union([z.literal(""), z.string().regex(/^[0-6]$/)]),
      starts_at: z.union([z.literal(""), z.string().regex(/^\d{2}:\d{2}(:\d{2})?$/)]),
    })
    .safeParse(Object.fromEntries([...form].filter(([k]) => !k.startsWith("$"))));
  if (!p.success) return { ok: false, message: "Confira os dados." };
  const supabase = await createClient();
  const { error } = await supabase.rpc("update_ark", {
    p_ark: p.data.id,
    p_address: p.data.address,
    p_complement: p.data.complement,
    p_weekday: p.data.weekday === "" ? null : Number(p.data.weekday),
    p_starts_at: p.data.starts_at || null,
  });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return { ok: true, message: "Encontro atualizado." };
}

// ---------------------------------------------------------------- usuários (só administrador)
const FINANCE = ["admin", "tesoureiro", "operador", "aprovador", "auditor", "lideranca"] as const;
const ALL_LEVELS = [...FINANCE, "pastor_presidente", "pastor_local", "pastor_auxiliar", "supervisor_arcas", "lider_arca", "lider_setor"] as const;

const unitField = z.preprocess((v) => v || undefined, z.uuid().optional());
const needsUnit = (level: string) => level === "pastor_local" || level === "pastor_auxiliar";
/** Só estes níveis escolhem a unidade. O líder herda a do setor ou da arca, e o presidente cuida de todas. */
const unitFor = (level: string, id?: string) => (needsUnit(level) || level === "supervisor_arcas" ? (id ?? null) : null);

export type NewAccessState = (NonNullable<ActionState> & { login?: { name: string; email: string; password: string; phone: string; emailed: boolean } }) | null;

export async function createAccess(_: NewAccessState, form: FormData): Promise<NewAccessState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador cria usuários." };
  const parsed = z
    .object({
      name: z.string().trim().min(2, "Informe o nome.").max(120),
      email: z.string().trim().toLowerCase().email("E-mail inválido."),
      phone,
      level: z.enum(ALL_LEVELS),
      unit: unitField,
      sector: z.uuid().optional(),
      ark: z.uuid().optional(),
      helper: z.enum(["sim", "nao"]).optional(),
    })
    .safeParse(Object.fromEntries([...form].filter(([k]) => !k.startsWith("$"))));
  if (!parsed.success) return { ok: false, message: parsed.error.issues[0].message };
  const { name, email, level, unit, sector, ark } = parsed.data;
  if (needsUnit(level) && !unit) return { ok: false, message: "Escolha a unidade." };
  if (level === "lider_setor" && !sector) return { ok: false, message: "Escolha o setor." };
  if (level === "lider_arca" && !ark) return { ok: false, message: "Escolha a arca." };
  const isFinance = (FINANCE as readonly string[]).includes(level);

  // 1) O banco confere, com a sessão de quem pediu, se é administrador com verificação em duas etapas.
  const supabase = await createClient({ wholeChurch: true });
  const { data: existing, error: denied } = await supabase.rpc("user_for_access", { p_org: me.org.id, p_email: email });
  if (denied) return { ok: false, message: friendlyError(denied) };
  if (isFinance) {
    const { error } = await supabase.rpc("invite_member", { p_org: me.org.id, p_email: email, p_role: level });
    if (error) return { ok: false, message: friendlyError(error) };
  }

  // Confere antes de criar o login: sem isto, a pessoa ficaria com um login sem acesso.
  const helper = !isFinance && (level === "lider_setor" || level === "lider_arca") && parsed.data.helper === "sim";
  if ((level === "lider_setor" || level === "lider_arca") && !helper) {
    const { data: leaders } = await supabase.rpc("church_leaders", { p_org: me.org.id });
    const current = ((leaders ?? []) as Leader[]).find((l) => !l.is_helper && (level === "lider_setor" ? l.sector_id === sector : l.ark_id === ark));
    if (current) return { ok: false, message: `${current.full_name} já é líder aqui. Escolha Auxiliar ou use Tornar líder na lista abaixo.` };
  }

  // 2) Quem ainda não tem login ganha um, com senha provisória.
  let userId = existing as string | null;
  let password = "";
  if (!userId) {
    const login = await createLogin(name, email);
    if (!("userId" in login)) return { ok: false, message: "error" in login ? login.error : "Este e-mail acabou de ser cadastrado. Tente de novo." };
    ({ userId, password } = login);
  }

  // 3) A liderança é ligada ao setor ou à arca.
  if (!isFinance) {
    const { error } = await supabase.rpc("grant_level", {
      p_org: me.org.id,
      p_user: userId,
      p_name: name,
      p_phone: parsed.data.phone,
      p_level: level,
      p_unit: unitFor(level, unit),
      p_sector: level === "lider_setor" ? sector : null,
      p_ark: level === "lider_arca" ? ark : null,
      p_helper: helper,
    });
    if (error && !password) return { ok: false, message: error.code === "23505" ? "Esta pessoa já tem este acesso." : friendlyError(error) };
    if (error) return { ok: false, message: `O login foi criado, mas o acesso não: ${friendlyError(error)} Tente de novo com o mesmo e-mail.` };
  }
  refresh();
  if (!password) return { ok: true, message: "Acesso liberado. A pessoa entra com o e-mail e a senha que já usa." };
  const emailed = await emailAccess(email);
  return { ok: true, message: "Usuário criado.", login: { name, email, password, phone: parsed.data.phone.replace(/\D/g, ""), emailed } };
}

/** Troca o nível de quem já entra no sistema. O banco faz a troca inteira ou nada, e confere quem pediu. */
export async function changeAccess(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador muda o nível de alguém." };
  const p = z
    .object({
      user: z.uuid().optional(),
      email: z.email().optional(),
      grant: z.uuid().optional(),
      level: z.enum(ALL_LEVELS),
      unit: unitField,
      sector: z.uuid().optional(),
      ark: z.uuid().optional(),
      helper: z.enum(["sim", "nao"]).optional(),
      keep: z.literal("on").optional(),
    })
    .safeParse(Object.fromEntries([...form].filter(([k]) => !k.startsWith("$"))));
  if (!p.success) return { ok: false, message: "Confira os dados." };
  const { level, unit, sector, ark } = p.data;
  if (needsUnit(level) && !unit) return { ok: false, message: "Escolha a unidade." };
  if (level === "lider_setor" && !sector) return { ok: false, message: "Escolha o setor." };
  if (level === "lider_arca" && !ark) return { ok: false, message: "Escolha a arca." };
  const supabase = await createClient({ wholeChurch: true });
  // Quem ainda não entrou pela primeira vez aparece só pelo e-mail.
  let user = p.data.user ?? null;
  if (!user && p.data.email) {
    const { data, error } = await supabase.rpc("user_for_access", { p_org: me.org.id, p_email: p.data.email });
    if (error) return { ok: false, message: friendlyError(error) };
    user = data as string | null;
  }
  if (!user) return { ok: false, message: "Esta pessoa ainda não tem login. Crie de novo em Novo usuário, com o mesmo e-mail." };
  const { error } = await supabase.rpc("change_level", {
    p_org: me.org.id,
    p_user: user,
    p_grant: p.data.grant ?? null,
    p_level: level,
    p_unit: unitFor(level, unit),
    p_sector: level === "lider_setor" ? sector : null,
    p_ark: level === "lider_arca" ? ark : null,
    p_helper: (level === "lider_setor" || level === "lider_arca") && p.data.helper === "sim",
    p_keep: p.data.keep === "on",
  });
  if (error) return { ok: false, message: error.code === "23505" ? "Esta pessoa já tem este acesso." : friendlyError(error) };
  refresh();
  return { ok: true, message: "Nível alterado." };
}

export async function makeLeader(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return { ok: false, message: "Acesso inválido." };
  const { error } = await (await createClient({ wholeChurch: true })).rpc("make_leader", { p_grant: id.data });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return { ok: true, message: "Liderança trocada." };
}

export async function revokeAccess(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const id = z.uuid().safeParse(form.get("id"));
  if (!id.success) return { ok: false, message: "Acesso inválido." };
  const supabase = await createClient({ wholeChurch: true });
  const { error } = await supabase.rpc("revoke_access", { p_grant: id.data });
  if (error) return { ok: false, message: friendlyError(error) };
  refresh();
  return { ok: true, message: "Acesso retirado." };
}

/** Perdeu o celular ou a senha: nova senha provisória e autenticador zerado, para a pessoa fazer o primeiro acesso de novo. */
export async function resetAccess(_: NewAccessState, form: FormData): Promise<NewAccessState> {
  const me = await requireChurch();
  if (!me.isAdmin) return { ok: false, message: "Só o administrador recria a entrada de alguém." };
  const id = z.uuid().safeParse(form.get("user"));
  if (!id.success) return { ok: false, message: "Usuário inválido." };
  if (id.data === me.userId) return { ok: false, message: "Para a sua própria entrada, use Esqueci minha senha ou peça a outro administrador." };

  // A pessoa precisa ter um acesso ativo nesta igreja, lido com a sessão do administrador (RLS).
  const supabase = await createClient({ wholeChurch: true });
  const [grant, member] = await Promise.all([
    supabase.from("access_grants").select("person:people(full_name, phone)").eq("organization_id", me.org.id).eq("user_id", id.data).is("revoked_at", null).limit(1).maybeSingle(),
    supabase.from("memberships").select("id").eq("organization_id", me.org.id).eq("user_id", id.data).eq("is_active", true).maybeSingle(),
  ]);
  if (!grant.data && !member.data) return { ok: false, message: "Esta pessoa não tem acesso ativo." };
  const { data: profile } = await supabase.from("profiles").select("full_name").eq("id", id.data).maybeSingle();
  const person = grant.data?.person as unknown as { full_name: string; phone: string | null } | null;

  const login = await resetLogin(id.data);
  if ("error" in login) return { ok: false, message: login.error };
  const emailed = await emailAccess(login.email);
  return { ok: true, message: "Entrada recriada.", login: { ...login, emailed, name: person?.full_name || profile?.full_name || login.email, phone: person?.phone ?? "" } };
}
