import "server-only";
import { createClient } from "@/lib/supabase/server";
import type { ReferralStatus } from "@/lib/sectors";

export type Referral = {
  id: string;
  sector_id: string;
  person_id: string;
  status: ReferralStatus;
  note: string | null;
  created_at: string;
  created_by: string | null;
  taken_at: string | null;
  taken_by: string | null;
  person: { full_name: string; phone: string | null } | null;
};
const COLUMNS = "id, sector_id, person_id, status, note, created_at, created_by, taken_at, taken_by, person:people(full_name, phone)";

/** Encaminhamentos abertos de um setor, do mais antigo para o mais novo. Nulo quando a consulta falha. */
export async function listSectorReferrals(sector: string): Promise<Referral[] | null> {
  const { data, error } = await (await createClient()).from("sector_referrals").select(COLUMNS).eq("sector_id", sector).is("closed_at", null).order("created_at").limit(200);
  if (error) console.error("encaminhamentos indisponíveis", error.code);
  return error ? null : (data as unknown as Referral[]);
}

/** Os últimos encaminhamentos de uma pessoa que quem está logado pode ver. */
export async function listPersonReferrals(person: string): Promise<Referral[] | null> {
  const { data, error } = await (await createClient()).from("sector_referrals").select(COLUMNS).eq("person_id", person).order("created_at", { ascending: false }).limit(10);
  if (error) console.error("encaminhamentos indisponíveis", error.code);
  return error ? null : (data as unknown as Referral[]);
}

/** Quantas pessoas ainda esperam o primeiro atendimento em cada setor. */
export async function countWaiting(sectors: string[]): Promise<Map<string, number>> {
  const counts = new Map<string, number>();
  if (!sectors.length) return counts;
  const { data } = await (await createClient()).from("sector_referrals").select("sector_id").eq("status", "aberto").in("sector_id", sectors);
  for (const r of data ?? []) counts.set(r.sector_id, (counts.get(r.sector_id) ?? 0) + 1);
  return counts;
}
