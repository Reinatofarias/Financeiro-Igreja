"use server";

import { redirect } from "next/navigation";
import { z } from "zod";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createAdminClient } from "@/lib/supabase/admin";

const schema = z.object({
  slug: z.string().max(80),
  name: z.string().trim().min(2, "Escreva o seu nome.").max(120, "O nome ficou longo demais."),
  phone: z.string().transform((v) => v.replace(/\D/g, "")).pipe(z.string().regex(/^\d{10,13}$/, "Confira o WhatsApp, com o DDD.")),
  people: z.coerce.number().int().min(1).max(10, "Cada inscrição vale para até 10 pessoas."),
});

// Sem login. O banco confere as vagas e se as inscrições estão abertas.
export async function registerForEvent(_: ActionState, form: FormData): Promise<ActionState> {
  if (form.get("site")) return { ok: false, message: "Não foi possível concluir a inscrição." }; // campo escondido que só robô preenche
  const p = schema.safeParse({ slug: form.get("slug"), name: form.get("name") ?? "", phone: form.get("phone") ?? "", people: form.get("people") ?? 1 });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { data, error } = await createAdminClient().rpc("register_for_event", {
    p_slug: p.data.slug, p_name: p.data.name, p_phone: p.data.phone, p_people: p.data.people,
    p_first_visit: form.get("first") === "on", p_consent: form.get("consent") === "on",
  });
  if (error) return { ok: false, message: friendlyError(error) };
  redirect(`/360/ingresso/${data}`);
}
