import "server-only";
import { sendPush, type Device, type PushMessage } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";

/** Avisa a equipe do Ensinai no celular. Uma falha fica no registro e não atrapalha o aluno. */
export async function notifyTeachers(kind: "ensinai_inscricao" | "ensinai_pergunta", message: PushMessage) {
  try {
    const { data, error } = await createAdminClient().rpc("ensinai_devices", { p_kind: kind });
    if (error) throw new Error(error.code);
    await sendPush((data as Device[]).map((device) => ({ device, message })));
  } catch (e) {
    console.error("ensinai: aviso não enviado", (e as Error).message);
  }
}
