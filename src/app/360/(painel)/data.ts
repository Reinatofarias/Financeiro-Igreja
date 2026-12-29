import "server-only";
import { cache } from "react";
import type { ChurchContext, GrantLevel } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export type Sector = { id: string; slug: string; base: string; unit_id: string; name: string; description: string | null };
export type Ark = {
  id: string;
  slug: string;
  unit_id: string;
  name: string;
  color: string;
  address: string | null;
  complement: string | null;
  weekday: number | null;
  starts_at: string | null;
  for_leaders: boolean;
};
export type Leader = { level: GrantLevel; sector_id: string | null; ark_id: string | null; person_id: string; full_name: string; is_helper: boolean };
export type Person = {
  id: string;
  full_name: string;
  phone: string | null;
  email: string | null;
  birth_date: string | null;
  kind: "membro" | "congregado" | "visitante";
  guardian_name: string | null;
  guardian_phone: string | null;
  consent_on: string | null;
  is_active: boolean;
  user_id: string | null;
};

export { KIND_LABEL } from "./labels";
export const WEEKDAYS = ["Domingo", "Segunda-feira", "Terça-feira", "Quarta-feira", "Quinta-feira", "Sexta-feira", "Sábado"];
export const PERSON_COLUMNS = "id, full_name, phone, email, birth_date, kind, guardian_name, guardian_phone, consent_on, is_active, user_id";

/** Quando duas unidades têm o mesmo setor ou arca, o nome leva a unidade: "Kids (Sede)". */
function named<T extends { name: string }>(rows: unknown[] | null): T[] {
  const list = (rows ?? []) as (T & { unit: { name: string } | null })[];
  return list.map(({ unit, ...row }) => ({ ...row, name: unit && list.filter((o) => o.name === row.name).length > 1 ? `${row.name} (${unit.name})` : row.name }) as unknown as T);
}

/** Com `wholeChurch`, ignora a unidade escolhida no alto da tela. */
export const listSectors = cache(async (org: string, wholeChurch = false): Promise<Sector[]> => {
  const { data } = await (await createClient({ wholeChurch })).from("sectors").select("id, slug, base, unit_id, name, description, unit:units(name)").eq("organization_id", org).eq("is_active", true).order("sort");
  return named<Sector>(data);
});

export const listArks = cache(async (org: string, wholeChurch = false): Promise<Ark[]> => {
  const { data } = await (await createClient({ wholeChurch }))
    .from("arks")
    .select("id, slug, unit_id, name, color, address, complement, weekday, starts_at, for_leaders, unit:units(name)")
    .eq("organization_id", org)
    .eq("is_active", true)
    .order("sort");
  return named<Ark>(data);
});

export const listLeaders = cache(async (org: string): Promise<Leader[]> => {
  const { data } = await (await createClient()).rpc("church_leaders", { p_org: org });
  return (data ?? []) as Leader[];
});

export const mySectors = async (me: ChurchContext) => (await listSectors(me.org.id)).filter((s) => me.leadsSector(s.id));
export const myArks = async (me: ChurchContext) => (await listArks(me.org.id)).filter((a) => me.leadsArk(a.id));

/** Quem lidera e quem auxilia um setor ou uma arca. */
export function leadership(leaders: Leader[], id: string) {
  const here = leaders.filter((l) => l.sector_id === id || l.ark_id === id);
  const names = (helper: boolean) => here.filter((l) => l.is_helper === helper).map((l) => l.full_name).join(", ");
  const leader = names(false), helpers = names(true);
  return { leader, helpers: here.filter((l) => l.is_helper).length, text: `${leader ? `Líder: ${leader}.` : "Ainda sem líder."}${helpers ? ` Auxiliares: ${helpers}.` : ""}` };
}

/** Quantas pessoas há em cada setor ou arca que quem está logado cuida. */
export async function countPeople(table: "sector_people" | "ark_people", ids: string[]): Promise<Map<string, number>> {
  const column = table === "sector_people" ? "sector_id" : "ark_id";
  const supabase = await createClient();
  const counts = await Promise.all(ids.map((id) => supabase.from(table).select("id", { count: "exact", head: true }).eq(column, id)));
  return new Map(ids.map((id, i) => [id, counts[i].count ?? 0]));
}

export function meetingLabel(ark: Ark): string {
  const when = [ark.weekday === null ? "" : WEEKDAYS[ark.weekday], ark.starts_at ? `às ${ark.starts_at.slice(0, 5)}` : ""].filter(Boolean).join(" ");
  return when || "Dia e horário a definir";
}
