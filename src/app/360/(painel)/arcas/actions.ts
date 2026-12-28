"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { readVisitors } from "@/lib/arks";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const slug = z.string().regex(/^[a-z0-9-]{2,40}$/);
const meetingSchema = z.object({
  ark: z.uuid(),
  slug,
  id: z.uuid().optional(),
  date: z.iso.date("Escolha a data do encontro."),
  topic: z.string().trim().max(120, "O tema passou de 120 letras."),
  notes: z.string().trim().max(1000, "As anotações passaram de 1.000 letras."),
  extra: z.coerce.number("Informe um número de visitantes.").int().min(0).max(200, "Informe até 200 visitantes."),
});

export async function saveMeeting(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = meetingSchema.safeParse({
    ark: form.get("ark"), slug: form.get("slug"), id: form.get("id") ?? undefined, date: form.get("date"),
    topic: form.get("topic") ?? "", notes: form.get("notes") ?? "", extra: form.get("extra") || 0,
  });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const present = z.array(z.uuid()).max(500).safeParse(form.getAll("present"));
  if (!present.success) return { ok: false, message: "Lista de presença inválida." };
  const visitors = readVisitors(form.getAll("visitor_name"), form.getAll("visitor_phone"));
  if (visitors.some((v) => v.name.length < 2)) return { ok: false, message: "Informe o nome de cada visitante." };
  const { error } = await (await createClient()).rpc("save_ark_meeting", {
    p_ark: p.data.ark,
    p_id: p.data.id ?? null,
    p_date: p.data.date,
    p_topic: p.data.topic,
    p_notes: p.data.notes,
    p_extra: p.data.extra,
    p_present: present.data,
    p_visitors: visitors,
    p_consent: form.get("consent") === "on",
  });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  redirect(`/360/arcas/${p.data.slug}`);
}

export async function deleteMeeting(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ id: z.uuid(), slug }).safeParse({ id: form.get("id"), slug: form.get("slug") });
  if (!p.success) return { ok: false, message: "Encontro inválido." };
  const { data, error } = await (await createClient()).from("ark_meetings").delete().eq("id", p.data.id).select("id");
  if (error) return { ok: false, message: friendlyError(error) };
  if (!data.length) return { ok: false, message: "Você não cuida desta arca." };
  revalidatePath("/360", "layout");
  redirect(`/360/arcas/${p.data.slug}`);
}

const prayerSchema = z.object({ ark: z.uuid(), person: z.uuid().nullable(), request: z.string().trim().min(3, "Escreva o pedido.").max(600, "O pedido passou de 600 letras.") });

export async function addPrayer(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = prayerSchema.safeParse({ ark: form.get("ark"), person: form.get("person") || null, request: form.get("request") ?? "" });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).rpc("add_prayer_request", { p_ark: p.data.ark, p_person: p.data.person, p_request: p.data.request });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: "Pedido guardado." };
}

export async function updatePrayer(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ id: z.uuid(), step: z.enum(["orei", "respondido", "reabrir", "apagar"]) }).safeParse({ id: form.get("id"), step: form.get("step") });
  if (!p.success) return { ok: false, message: "Pedido inválido." };
  const supabase = await createClient();
  const { error } = p.data.step === "apagar"
    ? await supabase.from("prayer_requests").delete().eq("id", p.data.id)
    : await supabase.rpc("update_prayer_request", { p_id: p.data.id, p_step: p.data.step });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return null;
}
