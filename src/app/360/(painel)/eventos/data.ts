import "server-only";
import { createClient } from "@/lib/supabase/server";

export type ChurchEvent = {
  id: string;
  slug: string;
  title: string;
  description: string | null;
  location: string | null;
  starts_at: string;
  ends_at: string | null;
  sector_id: string | null;
  registration: boolean;
  capacity: number | null;
  status: "rascunho" | "publicado" | "cancelado";
};
const COLUMNS = "id, slug, title, description, location, starts_at, ends_at, sector_id, registration, capacity, status";

/** Os que ainda não terminaram ou, em `past`, os últimos que já passaram. Nulo quando a consulta falha. */
export async function listEvents(org: string, past: boolean): Promise<ChurchEvent[] | null> {
  const query = (await createClient()).from("events").select(COLUMNS).eq("organization_id", org).limit(100);
  const now = new Date().toISOString();
  // Sem hora para terminar, o evento conta como atual até três horas depois de começar (igual ao banco).
  const soon = new Date(Date.now() - 3 * 3_600_000).toISOString();
  const { data, error } = await (past
    ? query.or(`ends_at.lte.${now},and(ends_at.is.null,starts_at.lte.${soon})`).order("starts_at", { ascending: false })
    : query.or(`ends_at.gt.${now},and(ends_at.is.null,starts_at.gt.${soon})`).order("starts_at"));
  if (error) console.error("eventos indisponíveis", error.code);
  return error ? null : (data as ChurchEvent[]);
}

export async function getEvent(id: string): Promise<ChurchEvent | null> {
  const { data } = await (await createClient()).from("events").select(COLUMNS).eq("id", id).maybeSingle();
  return data as ChurchEvent | null;
}

export type Totals = { people: number; arrived: number };
export async function eventTotals(org: string): Promise<Map<string, Totals>> {
  const { data } = await (await createClient()).rpc("event_totals", { p_org: org });
  return new Map(((data ?? []) as (Totals & { event_id: string })[]).map((t) => [t.event_id, t]));
}

export type Registration = {
  id: string;
  group_id: string;
  emailed_at: string | null;
  /** Inscrições antigas não têm. Para quem só recebe na porta, o documento vem com o começo escondido. */
  city?: string | null;
  document_type?: "cpf" | "rg" | null;
  document?: string | null;
  email?: string | null;
  full_name: string;
  phone: string;
  people: number;
  first_visit: boolean;
  checked_in_at: string | null;
};
/** Em ordem alfabética, como a equipe procura na porta. O Supabase devolve até mil por vez. */
export async function listRegistrations(event: string): Promise<Registration[]> {
  const supabase = await createClient();
  const all: Registration[] = [];
  const details = new Map<string, Partial<Registration>>();
  for (let from = 0; ; from += 1000) {
    const { data } = await supabase.rpc("event_people", { p_event: event }).order("id").range(from, from + 999);
    for (const d of (data ?? []) as Registration[]) details.set(d.id, d);
    if ((data?.length ?? 0) < 1000) break;
  }
  for (let from = 0; ; from += 1000) {
    const { data } = await supabase.from("event_registrations").select("id, group_id, full_name, phone, people, first_visit, checked_in_at, emailed_at").eq("event_id", event).order("full_name").order("id").range(from, from + 999);
    all.push(...((data ?? []) as Registration[]).map((r) => ({ ...r, ...details.get(r.id) })));
    if ((data?.length ?? 0) < 1000) return all;
  }
}
