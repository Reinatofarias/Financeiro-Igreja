"use server";

import { revalidatePath } from "next/cache";
import { after } from "next/server";
import { z } from "zod";
import { listSectors } from "../data";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { sendPush, type Device } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

const referSchema = z.object({ person: z.uuid(), sector: z.uuid("Escolha o setor."), note: z.string().trim().max(400, "O recado passou de 400 letras.") });

export async function referPerson(_: ActionState, form: FormData): Promise<ActionState> {
  const me = await requireChurch();
  const p = referSchema.safeParse({ person: form.get("person"), sector: form.get("sector"), note: form.get("note") ?? "" });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const sector = (await listSectors(me.org.id)).find((s) => s.id === p.data.sector);
  if (!sector) return { ok: false, message: "Escolha o setor." };
  const { error } = await (await createClient()).rpc("refer_person", { p_sector: sector.id, p_person: p.data.person, p_note: p.data.note });
  if (error) return { ok: false, message: friendlyError(error) };
  after(() => notifySector(sector));
  revalidatePath("/360", "layout");
  return { ok: true, message: `Encaminhado para ${sector.name}.` };
}

export async function moveReferral(_: ActionState, form: FormData): Promise<ActionState> {
  await requireChurch();
  const p = z.object({ id: z.uuid(), status: z.enum(["atendendo", "concluido", "cancelado"]) }).safeParse({ id: form.get("id"), status: form.get("status") });
  if (!p.success) return { ok: false, message: "Encaminhamento inválido." };
  const { error } = await (await createClient()).rpc("move_referral", { p_id: p.data.id, p_status: p.data.status });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360", "layout");
  return null;
}

// Sem o nome da pessoa: o aviso aparece com o celular bloqueado.
async function notifySector(sector: { id: string; slug: string; name: string }) {
  try {
    const { data, error } = await createAdminClient().rpc("sector_notice_devices", { p_sector: sector.id, p_kind: "encaminhamento" });
    if (error) throw new Error(error.code);
    const message = { title: `Nova pessoa para ${sector.name}`, body: "Abra para ver quem foi encaminhado.", url: `/360/setores/${sector.slug}` };
    await sendPush((data as Device[]).map((device) => ({ device, message })));
  } catch (e) {
    console.error("encaminhamento: aviso não enviado", (e as Error).message);
  }
}
