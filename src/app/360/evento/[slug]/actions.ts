"use server";

import { redirect } from "next/navigation";
import { friendlyError, type ActionState } from "@/lib/errors";
import { sendTickets } from "@/lib/mail";
import { createAdminClient } from "@/lib/supabase/admin";

// Sem login. O banco confere os dados de cada pessoa, as vagas e se as inscrições estão abertas.
export async function registerForEvent(_: ActionState, form: FormData): Promise<ActionState> {
  if (form.get("site")) return { ok: false, message: "Não foi possível concluir a inscrição." }; // campo escondido que só robô preenche
  const text = (name: string) => String(form.get(name) ?? "").slice(0, 300);
  const people = form.getAll("person").slice(0, 11).map(String).map((id) => ({
    name: text(`name.${id}`), phone: text(`phone.${id}`), city: text(`city.${id}`),
    document_type: text(`type.${id}`), document: text(`document.${id}`), first: form.get(`first.${id}`) === "on",
  }));
  const { data, error } = await createAdminClient().rpc("register_people", {
    p_slug: text("slug"), p_people: people, p_email: text("email"), p_consent: form.get("consent") === "on",
  });
  if (error) return { ok: false, message: friendlyError(error) };
  await sendTickets(data as string).catch(() => false); // o ingresso aparece na tela de qualquer jeito
  redirect(`/360/ingresso/${data}`);
}
