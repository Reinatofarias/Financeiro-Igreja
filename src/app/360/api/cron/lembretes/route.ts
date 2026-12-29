import { NextResponse, type NextRequest } from "next/server";
import { reminderText, type ArkReminder } from "@/lib/arks";
import { cronAuthorized } from "@/lib/cron";
import { dailyNoticeText, type DailyNotice } from "@/lib/notices";
import { sendPush, type Device } from "@/lib/push";
import { reportError } from "@/lib/report-error";
import { rosterReminderText, type RosterReminder } from "@/lib/roster";
import { createAdminClient } from "@/lib/supabase/admin";
import { visitorReminderText } from "@/lib/visitors";

// Uma vez por dia, de manhã (vercel.json): lembra os líderes de chamar os visitantes antes da arca e de
// mandar mensagem a eles no dia seguinte, avisa quem tem visitante esperando contato, quem está escalado e quem cuida de escala, evento, arcas ou contas a pagar. 
// Também tira o CPF e o RG das inscrições de eventos que passaram há 30 dias. O banco marca o que já saiu, então repetir não duplica.
export const maxDuration = 60;
export const dynamic = "force-dynamic";

export async function GET(request: NextRequest) {
  if (!cronAuthorized(request)) return new NextResponse("Não autorizado", { status: 401 });
  const admin = createAdminClient();
  const [arks, visitors, rosters, daily, documents] = await Promise.all([admin.rpc("claim_ark_reminders"), admin.rpc("claim_visitor_reminders"), admin.rpc("claim_roster_reminders"), admin.rpc("claim_daily_notices"), admin.rpc("expire_event_documents")]);
  for (const [event, { error }] of [["ark_reminders", arks], ["visitor_reminders", visitors], ["roster_reminders", rosters], ["daily_notices", daily], ["expire_event_documents", documents]] as const) {
    if (error) {
      console.error(JSON.stringify({ level: "error", event, code: error.code }));
      await reportError("/360/api/cron/lembretes", `${event} ${error.code}`);
    }
  }
  const device = ({ endpoint, p256dh, auth }: Device) => ({ endpoint, p256dh, auth });
  const items = [
    ...((arks.data ?? []) as (Device & ArkReminder)[]).map((r) => ({ device: device(r), message: reminderText(r) })),
    ...((visitors.data ?? []) as (Device & { mine: number; unassigned: number })[]).map((r) => ({ device: device(r), message: visitorReminderText(r) })),
    ...((rosters.data ?? []) as (Device & RosterReminder)[]).map((r) => ({ device: device(r), message: rosterReminderText(r) })),
    ...((daily.data ?? []) as (Device & DailyNotice)[]).map((r) => ({ device: device(r), message: dailyNoticeText(r) })),
  ];
  const sent = await sendPush(items); // o que deu certo sai mesmo se a outra consulta falhar
  return NextResponse.json({ lembretes: items.length, enviados: sent }, { status: arks.error || visitors.error || rosters.error || daily.error || documents.error ? 500 : 200 });
}
