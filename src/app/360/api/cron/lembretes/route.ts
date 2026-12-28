import { NextResponse, type NextRequest } from "next/server";
import { reminderText, type ArkReminder } from "@/lib/arks";
import { cronAuthorized } from "@/lib/cron";
import { sendPush, type Device } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";

// Uma vez por dia, de manhã (vercel.json): lembra os líderes de chamar os visitantes antes da arca e de
// mandar mensagem a eles no dia seguinte. O banco marca o que já saiu, então repetir não duplica.
export const maxDuration = 60;
export const dynamic = "force-dynamic";

export async function GET(request: NextRequest) {
  if (!cronAuthorized(request)) return new NextResponse("Não autorizado", { status: 401 });
  const { data, error } = await createAdminClient().rpc("claim_ark_reminders");
  if (error) {
    console.error(JSON.stringify({ level: "error", event: "ark_reminders", code: error.code }));
    return NextResponse.json({ erro: "lembretes indisponíveis" }, { status: 500 });
  }
  const rows = data as (Device & ArkReminder)[];
  const sent = await sendPush(rows.map((r) => ({ device: { endpoint: r.endpoint, p256dh: r.p256dh, auth: r.auth }, message: reminderText(r) })));
  return NextResponse.json({ lembretes: rows.length, enviados: sent });
}
