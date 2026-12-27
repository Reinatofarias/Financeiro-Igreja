import "server-only";
import { createClient } from "@/lib/supabase/server";
import type { RosterStatus, Song } from "@/lib/roster";

export type Roster = { id: string; sector_id: string; title: string; on_date: string; starts_at: string; notes: string | null; songs: Song[] };
export type RosterSummary = Omit<Roster, "notes" | "songs"> & { people: { status: RosterStatus; sent_at: string | null }[] };
export type DutyRole = { id: string; name: string; is_active: boolean };

/** Nulo quando as tabelas de escala ainda não existem no Supabase. */
export async function listRosters(sectorIds: string[], today: string, past = false, limit = 60): Promise<RosterSummary[] | null> {
  if (!sectorIds.length) return [];
  const query = (await createClient()).from("rosters").select("id, sector_id, title, on_date, starts_at, people:roster_people(status, sent_at)").in("sector_id", sectorIds);
  const { data, error } = await (past ? query.lt("on_date", today) : query.gte("on_date", today))
    .order("on_date", { ascending: !past })
    .order("starts_at")
    .limit(limit);
  if (error) console.error("escalas indisponíveis", error.code);
  return error ? null : (data as RosterSummary[]);
}

export async function listDutyRoles(sector: string): Promise<DutyRole[] | null> {
  const { data, error } = await (await createClient()).from("duty_roles").select("id, name, is_active").eq("sector_id", sector).order("sort").order("created_at");
  return error ? null : data;
}
