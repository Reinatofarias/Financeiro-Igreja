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

export type Prayer = { id: string; ark_id: string; request: string; created_at: string; last_prayed_at: string | null; answered_at: string | null; person: { full_name: string } | null };

/** Pedidos em aberto e os últimos respondidos. Nulo quando a consulta falha. */
export async function listPrayers(ark: string): Promise<Prayer[] | null> {
  const { data, error } = await (await createClient())
    .from("prayer_requests")
    .select("id, ark_id, request, created_at, last_prayed_at, answered_at, person:people(full_name)")
    .eq("ark_id", ark)
    .order("answered_at", { ascending: false, nullsFirst: true })
    .order("created_at", { ascending: false })
    .limit(100);
  if (error) console.error("pedidos de oração indisponíveis", error.code);
  return error ? null : ((data ?? []) as unknown as Prayer[]);
}

/** Quantos pedidos em aberto há em cada arca que quem está logado cuida. */
export async function countOpenPrayers(org: string): Promise<Map<string, number>> {
  const { data } = await (await createClient()).from("prayer_requests").select("ark_id").eq("organization_id", org).is("answered_at", null).limit(1000);
  const counts = new Map<string, number>();
  for (const { ark_id } of data ?? []) counts.set(ark_id, (counts.get(ark_id) ?? 0) + 1);
  return counts;
}
