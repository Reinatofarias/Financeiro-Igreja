"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { mailReady, sendTickets } from "@/lib/mail";
import { createClient } from "@/lib/supabase/server";

const optional = <T extends z.ZodType>(s: T) => z.preprocess((v) => (v === "" || v === undefined ? null : v), s.nullable());
const time = z.string().regex(/^\d{2}:\d{2}(:\d{2})?$/, "Informe a hora.");
const schema = z.object({
  id: optional(z.uuid()),
  title: z.string().trim().min(2, "Informe o nome do evento.").max(100, "O nome ficou longo demais."),
  description: z.string().trim().max(3000, "A descrição passou de 3.000 letras."),
  location: z.string().trim().max(160, "O local ficou longo demais."),
  date: z.iso.date("Escolha o dia."),
  time,
  endDate: optional(z.iso.date("Confira o dia em que termina.")),
  endTime: optional(time),
  sector: optional(z.uuid()),
  capacity: optional(z.coerce.number("Confira o número de vagas.").int().min(1, "Confira o número de vagas.").max(20000, "Confira o número de vagas.")),
});

export async function saveEvent(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = schema.safeParse(Object.fromEntries([...form].filter(([k]) => !k.startsWith("$"))));
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const v = p.data;
  const { data, error } = await (await createClient()).rpc("save_event", {
    p_id: v.id, p_org: me.org.id, p_title: v.title, p_description: v.description, p_location: v.location, p_date: v.date, p_time: v.time,
    p_end_date: v.endDate, p_end_time: v.endTime, p_sector: v.sector, p_registration: form.get("registration") === "on", p_capacity: v.capacity,
  });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  redirect(`/360/eventos/${data}`);
}

export async function setEventStatus(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ id: z.uuid(), status: z.enum(["rascunho", "publicado", "cancelado"]) }).safeParse({ id: form.get("id"), status: form.get("status") });
  if (!p.success) return { ok: false, message: "Não foi possível mudar o evento." };
  const { error } = await (await createClient()).rpc("set_event_status", { p_id: p.data.id, p_status: p.data.status });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: "" };
}

export async function deleteEvent(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const { error } = await (await createClient()).rpc("delete_event", { p_id: z.uuid().parse(form.get("id")) });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  redirect("/360/eventos");
}

/** Usada também no ingresso aberto pela câmera. Sem login ou sem cuidar do evento, o banco recusa. */
export async function checkIn(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ id: z.uuid(), arrived: z.enum(["sim", "nao"]) }).safeParse({ id: form.get("id"), arrived: form.get("arrived") });
  if (!p.success) return { ok: false, message: "Inscrição inválida." };
  const { error } = await (await createClient()).rpc("check_in_event", { p_id: p.data.id, p_arrived: p.data.arrived === "sim" });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: "" };
}

export async function removeRegistration(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const { error } = await (await createClient()).rpc("remove_registration", { p_id: z.uuid().parse(form.get("id")) });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: "" };
}

/** Manda de novo os ingressos por e-mail. */
export async function resendTickets(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const group = z.uuid().safeParse(form.get("group"));
  if (!me.oversees || !group.success) return { ok: false, message: "Só administradores e pastores reenviam ingressos." };
  const { data } = await (await createClient()).from("event_registrations").select("id").eq("group_id", group.data).limit(1);
  if (!data?.length) return { ok: false, message: "Inscrição não encontrada." };
  if (!mailReady()) return { ok: false, message: "O envio de e-mails do sistema ainda não foi ligado." };
  if (!(await sendTickets(group.data))) return { ok: false, message: "O e-mail não foi enviado. Tente de novo em alguns minutos." };
  revalidatePath("/360", "layout");
  return { ok: true, message: "E-mail enviado." };
}
