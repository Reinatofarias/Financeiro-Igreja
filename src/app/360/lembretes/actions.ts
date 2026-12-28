"use server";

import { z } from "zod";
import { requireMember } from "@/lib/auth/church";
import { pushPublicKey, sendPushToUser } from "@/lib/push";
import { createClient } from "@/lib/supabase/server";

type Result = { ok: true } | { ok: false; message: string };
const FAILED = "Não foi possível agora. Tente de novo em instantes.";

export async function reminderKey(): Promise<string | null> {
  await requireMember();
  try {
    return await pushPublicKey();
  } catch (e) {
    console.error("lembretes: chave indisponível", (e as Error).message);
    return null;
  }
}

const deviceSchema = z.object({ endpoint: z.url().max(1000), p256dh: z.string().max(100), auth: z.string().max(40) });

export async function saveDevice(input: unknown): Promise<Result> {
  const me = await requireMember();
  const p = deviceSchema.safeParse(input);
  if (!p.success) return { ok: false, message: FAILED };
  const { error } = await (await createClient()).rpc("save_push_device", { p_endpoint: p.data.endpoint, p_p256dh: p.data.p256dh, p_auth: p.data.auth });
  if (error) {
    console.error("lembretes: celular recusado", error.code);
    return { ok: false, message: error.code === "23514" ? "Este navegador não recebe lembretes. Tente pelo Chrome ou pelo Safari." : FAILED };
  }
  try {
    // O primeiro aviso chega na hora, para a pessoa ver que funcionou.
    await sendPushToUser(me.userId, { title: "Lembretes ativados", body: "Você vai ser avisado quando houver algo para fazer.", url: me.isLeader || me.isAdmin ? "/360/painel" : "/financeiro" });
  } catch (e) {
    console.error("lembretes: teste não enviado", (e as Error).message);
  }
  return { ok: true };
}

/** Diz se este aparelho avisa a conta que entrou. */
export async function deviceOn(endpoint: string): Promise<boolean> {
  await requireMember();
  const { data } = await (await createClient()).rpc("has_push_device", { p_endpoint: String(endpoint).slice(0, 1000) });
  return data === true;
}

export async function removeDevice(endpoint: string): Promise<Result> {
  await requireMember();
  const { error } = await (await createClient()).rpc("remove_push_device", { p_endpoint: String(endpoint).slice(0, 1000) });
  return error ? { ok: false, message: FAILED } : { ok: true };
}
