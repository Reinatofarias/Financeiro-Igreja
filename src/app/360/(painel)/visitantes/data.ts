import "server-only";
import { cache } from "react";
import type { ChurchContext } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";
import type { HOW_LABEL, SOURCE_LABEL, Step } from "@/lib/visitors";

export type Journey = {
  id: string;
  person_id: string;
  source: keyof typeof SOURCE_LABEL;
  step: Step;
  due_on: string | null;
  owner_id: string | null;
  ark_id: string | null;
  wants_ark: boolean;
  neighborhood: string | null;
  how_found: keyof typeof HOW_LABEL | null;
  prayer: string | null;
  created_at: string;
  closed_at: string | null;
  person: { full_name: string; phone: string | null } | null;
};
const COLUMNS = "id, person_id, source, step, due_on, owner_id, ark_id, wants_ark, neighborhood, how_found, prayer, created_at, closed_at, person:people(full_name, phone)";

/** Quem organiza os visitantes: administradores, pastores e líderes da Consolidação. O banco confere de novo. */
export async function managesVisitors(me: ChurchContext): Promise<boolean> {
  if (me.oversees) return true;
  const { data } = await (await createClient()).from("sectors").select("id").eq("organization_id", me.org.id).eq("slug", "consolidacao").maybeSingle();
  return !!data && me.leadsSector(data.id);
}

/** Do prazo mais antigo para o mais novo. Nulo quando a consulta falha. */
export async function listJourneys(org: string, closed = false): Promise<Journey[] | null> {
  const query = (await createClient()).from("visitor_journeys").select(COLUMNS).eq("organization_id", org).limit(300);
  const { data, error } = await (closed ? query.not("closed_at", "is", null).order("closed_at", { ascending: false }) : query.is("closed_at", null).order("due_on").order("created_at"));
  if (error) console.error("visitantes indisponíveis", error.code);
  return error ? null : (data as unknown as Journey[]);
}

export async function getJourney(id: string): Promise<Journey | null> {
  const { data } = await (await createClient()).from("visitor_journeys").select(COLUMNS).eq("id", id).maybeSingle();
  return data as unknown as Journey | null;
}

export type JourneyEvent = { id: string; step: Step; note: string | null; created_at: string; created_by: string | null };
export async function listEvents(journey: string): Promise<JourneyEvent[]> {
  const { data } = await (await createClient()).from("visitor_events").select("id, step, note, created_at, created_by").eq("journey_id", journey).order("created_at", { ascending: false }).limit(100);
  return (data ?? []) as JourneyEvent[];
}

export type Owner = { user_id: string; full_name: string; area: string | null };
export const listOwners = cache(async (org: string): Promise<Owner[]> => {
  const { data } = await (await createClient()).rpc("journey_owners", { p_org: org });
  return (data ?? []) as Owner[];
});

export async function visitorSummary(org: string, since: string): Promise<{ entered: number; joined: number; ended: number } | null> {
  const { data } = await (await createClient()).rpc("visitor_summary", { p_org: org, p_since: since });
  return data?.[0] ?? null;
}
