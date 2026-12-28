"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { after } from "next/server";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { sendPush, type Device } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

const moveSchema = z.object({
  id: z.uuid(),
  step: z.enum(["boas_vindas", "conversa", "arca", "integrado", "encerrado"]).nullable(),
  note: z.string().trim().max(600, "A anotação passou de 600 letras."),
});

export async function moveJourney(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = moveSchema.safeParse({ id: form.get("id"), step: form.get("step") || null, note: form.get("note") ?? "" });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const { error } = await (await createClient()).rpc("move_journey", { p_id: p.data.id, p_step: p.data.step, p_note: p.data.note });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  // Terminou: quem cuidava deixa de ver a pessoa, então volta para a lista.
  if (p.data.step === "integrado" || p.data.step === "encerrado") redirect("/360/visitantes");
  return { ok: true, message: p.data.step ? "Passo concluído." : "Anotação guardada." };
}

export async function assignJourney(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = z.object({ id: z.uuid(), owner: z.uuid().nullable() }).safeParse({ id: form.get("id"), owner: form.get("owner") || null });
  if (!p.success) return { ok: false, message: "Escolha quem vai cuidar." };
  const { error } = await (await createClient()).rpc("assign_journey", { p_id: p.data.id, p_owner: p.data.owner });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  if (p.data.owner && p.data.owner !== me.userId) after(() => notifyOwner(p.data.id));
  return { ok: true, message: p.data.owner ? "Responsável escolhido." : "Visitante sem responsável." };
}

export async function placeInArk(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ person: z.uuid(), ark: z.uuid() }).safeParse({ person: form.get("person"), ark: form.get("ark") });
  if (!p.success) return { ok: false, message: "Escolha a arca." };
  const { error } = await (await createClient()).rpc("add_to_group", { p_person: p.data.person, p_sector: null, p_ark: p.data.ark });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return { ok: true, message: "A pessoa já está na arca." };
}

// Sem o nome da pessoa: o aviso aparece com o celular bloqueado.
async function notifyOwner(journey: string) {
  try {
    const { data, error } = await createAdminClient().rpc("journey_owner_devices", { p_id: journey });
    if (error) throw new Error(error.code);
    const message = { title: "Um visitante espera por você", body: "Abra para ver quem é e mandar a mensagem.", url: `/360/visitantes/${journey}` };
    await sendPush((data as Device[]).map(({ endpoint, p256dh, auth }) => ({ device: { endpoint, p256dh, auth }, message })));
  } catch (e) {
    console.error("visitante: aviso não enviado", (e as Error).message);
  }
}
