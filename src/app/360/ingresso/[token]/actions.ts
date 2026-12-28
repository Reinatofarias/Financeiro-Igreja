"use server";

import { z } from "zod";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createAdminClient } from "@/lib/supabase/admin";

// Sem login: quem tem o ingresso pode desistir. O código do ingresso é a chave.
export async function cancelTicket(_: ActionState, form: FormData): Promise<ActionState> {
  const token = z.uuid().safeParse(form.get("token"));
  if (!token.success) return { ok: false, message: "Este ingresso não é válido." };
  const { error } = await createAdminClient().rpc("cancel_ticket", { p_token: token.data });
  if (error) return { ok: false, message: friendlyError(error) };
  return { ok: true, message: "Inscrição cancelada. Obrigado por avisar!" };
}
