import "server-only";
import { createClient } from "@/lib/supabase/server";

export type MeetingSummary = { id: string; ark_id: string; on_date: string; topic: string | null; present: number; visitors: number; listed: number };

/** Encontros do mais novo para o mais antigo. Nulo quando a consulta falha: a tela avisa em vez de dizer que não há nenhum. */
export async function listMeetings(org: string, since: string, ark?: string): Promise<MeetingSummary[] | null> {
  const { data, error } = await (await createClient()).rpc("ark_meeting_summary", { p_org: org, p_since: since, p_ark: ark ?? null });
  if (error) console.error("encontros das arcas indisponíveis", error.code);
  return error ? null : ((data ?? []) as MeetingSummary[]);
}

export type AttendancePerson = { id: string; name: string; visitor: boolean; present: boolean };

export async function listArkPeople(ark: string) {
  const { data } = await (await createClient()).from("ark_people").select("person:people(id, full_name, phone, kind, is_active)").eq("ark_id", ark);
  type Row = { person: { id: string; full_name: string; phone: string | null; kind: "membro" | "congregado" | "visitante"; is_active: boolean } | null };
  return ((data ?? []) as unknown as Row[]).flatMap((r) => r.person ?? []).sort((a, b) => a.full_name.localeCompare(b.full_name, "pt-BR"));
}
