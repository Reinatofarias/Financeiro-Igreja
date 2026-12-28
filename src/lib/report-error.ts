import "server-only";
import { sendPush, type Device } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";

/** Guarda o erro e avisa os administradores no celular. Nunca atrapalha quem está usando o sistema. */
export async function reportError(place: string, kind: string): Promise<void> {
  try {
    const { data, error } = await createAdminClient().rpc("report_error", { p_place: place, p_kind: kind });
    if (error) throw new Error(error.code);
    await sendPush((data as Device[]).map((device) => ({
      device,
      message: { title: "O sistema teve um erro", body: "Alguém pode não ter conseguido terminar o que estava fazendo. Toque para ver.", url: "/360/configuracoes/saude" },
    })));
  } catch (e) {
    console.error(JSON.stringify({ level: "error", event: "report_failed", code: (e as Error).message }));
  }
}
