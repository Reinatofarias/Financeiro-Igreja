"use server";

import { after } from "next/server";
import { z } from "zod";
import { friendlyError, type ActionState } from "@/lib/errors";
import { sendPush, type Device } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";
import { HOW_LABEL } from "@/lib/visitors";

const schema = z.object({
  unit: z.uuid("Escolha onde você está visitando.").optional(),
  name: z.string().trim().min(2, "Escreva o seu nome.").max(120, "O nome ficou longo demais."),
  phone: z.string().transform((v) => v.replace(/\D/g, "")).pipe(z.string().regex(/^\d{10,13}$/, "Confira o WhatsApp, com o DDD.")),
  neighborhood: z.string().trim().max(80, "O bairro ficou longo demais."),
  how: z.enum(Object.keys(HOW_LABEL) as [keyof typeof HOW_LABEL]).nullable(),
  prayer: z.string().trim().max(600, "O pedido passou de 600 letras."),
});
const DONE: ActionState = { ok: true, message: "" };

// Sem login: quem lê o QR code se cadastra. O banco só acrescenta, e a resposta é a mesma para quem já tinha cadastro.
export async function register(_: ActionState, form: FormData): Promise<ActionState> {
  if (form.get("site")) return DONE; // campo escondido que só robô preenche
  const p = schema.safeParse({ unit: form.get("unit") ?? undefined, name: form.get("name") ?? "", phone: form.get("phone") ?? "", neighborhood: form.get("neighborhood") ?? "", how: form.get("how") || null, prayer: form.get("prayer") ?? "" });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const admin = createAdminClient(p.data.unit);
  const { data: created, error } = await admin.rpc("register_visitor", {
    p_name: p.data.name, p_phone: p.data.phone, p_neighborhood: p.data.neighborhood, p_how: p.data.how,
    p_wants_ark: form.get("ark") === "on", p_prayer: p.data.prayer, p_consent: form.get("consent") === "on",
  });
  if (error) return { ok: false, message: friendlyError(error) };
  if (created) after(() => notifyManagers(p.data.unit));
  return DONE;
}

async function notifyManagers(unit?: string) {
  try {
    const { data, error } = await createAdminClient(unit).rpc("visitor_manager_devices");
    if (error) throw new Error(error.code);
    const message = { title: "Novo visitante cadastrado", body: "Abra para escolher quem vai dar as boas-vindas.", url: "/360/visitantes" };
    await sendPush((data as Device[]).map((device) => ({ device, message })));
  } catch (e) {
    console.error("visitantes: aviso não enviado", (e as Error).message);
  }
}
