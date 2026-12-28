"use server";

import { z } from "zod";
import { friendlyError } from "@/lib/errors";
import { pushPublicKey, sendPush } from "@/lib/push";
import { createClient } from "@/lib/supabase/server";

// Sem login: o link da escala diz de quem é o celular, e o banco confere se ela ainda está aberta.
type Result = { ok: true } | { ok: false; message: string };
const FAILED = "Não foi possível agora. Tente de novo em instantes.";
const link = z.uuid();
const address = z.url().max(1000);
const deviceSchema = z.object({ endpoint: address, p256dh: z.string().max(100), auth: z.string().max(40) });

export async function rosterKey(token: string): Promise<string | null> {
  if (!link.safeParse(token).success) return null;
  const { data } = await (await createClient()).rpc("roster_by_token", { p_token: token });
  if (!data?.open) return null;
  try {
    return await pushPublicKey();
  } catch (e) {
    console.error("escala: chave indisponível", (e as Error).message);
    return null;
  }
}

export async function rosterDeviceOn(token: string, endpoint: string): Promise<boolean> {
  if (!link.safeParse(token).success || !address.safeParse(endpoint).success) return false;
  const { data } = await (await createClient()).rpc("has_roster_device", { p_token: token, p_endpoint: endpoint });
  return data === true;
}

export async function saveRosterDevice(token: string, input: unknown): Promise<Result> {
  const p = deviceSchema.safeParse(input);
  if (!link.safeParse(token).success || !p.success) return { ok: false, message: FAILED };
  const { error } = await (await createClient()).rpc("save_roster_device", { p_token: token, p_endpoint: p.data.endpoint, p_p256dh: p.data.p256dh, p_auth: p.data.auth });
  if (error) return { ok: false, message: error.code === "23514" ? "Este navegador não recebe avisos. Tente pelo Chrome." : friendlyError(error) };
  try {
    // O primeiro aviso chega na hora, para a pessoa ver que funcionou. O banco já conferiu o endereço.
    await sendPush([{ device: p.data, message: { title: "Avisos ativados", body: "Você vai ser avisado na véspera de cada escala sua.", url: `/360/escala/${token}` } }]);
  } catch (e) {
    console.error("escala: teste não enviado", (e as Error).message);
  }
  return { ok: true };
}

export async function removeRosterDevice(token: string, endpoint: string): Promise<Result> {
  if (!link.safeParse(token).success) return { ok: false, message: FAILED };
  const { error } = await (await createClient()).rpc("remove_roster_device", { p_token: token, p_endpoint: String(endpoint).slice(0, 1000) });
  return error ? { ok: false, message: FAILED } : { ok: true };
}
