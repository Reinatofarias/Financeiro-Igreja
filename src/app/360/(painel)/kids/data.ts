import "server-only";
import { listSectors } from "../data";
import type { ChurchContext } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export type Kid = {
  id: string;
  full_name: string;
  birth_date: string;
  care: string | null;
  guardian_name: string;
  guardian_phone: string;
  pickup: string | null;
  photo_ok: boolean;
};
export type Checkin = { id: string; kid_id: string; on_date: string; in_at: string; out_at: string | null; out_note: string | null; number: number | null; called_at: string | null };
const COLUMNS = "id, full_name, birth_date, care, guardian_name, guardian_phone, pickup, photo_ok";
const CHECKIN = "id, kid_id, on_date, in_at, out_at, out_note, number, called_at"; // o código não é lido por ninguém

/** Quem cuida do Kids: a equipe do setor, administradores e pastores. O banco confere de novo. */
export async function servesKids(me: ChurchContext): Promise<boolean> {
  if (me.oversees) return true;
  if (!me.grants.some((g) => g.level === "lider_setor")) return false;
  const kids = (await listSectors(me.org.id)).find((s) => s.slug === "kids");
  return !!kids && me.leadsSector(kids.id);
}

/** Todas as crianças, em ordem alfabética. Nulo quando a consulta falha. */
export async function listKids(org: string): Promise<Kid[] | null> {
  const { data, error } = await (await createClient()).from("kids").select(COLUMNS).eq("organization_id", org).order("full_name").limit(1000);
  if (error) console.error("kids indisponível", error.code);
  return error ? null : (data as Kid[]);
}

export async function getKid(id: string): Promise<Kid | null> {
  const { data } = await (await createClient()).from("kids").select(COLUMNS).eq("id", id).maybeSingle();
  return data as Kid | null;
}

/** As entradas de hoje, as mais antigas primeiro. */
export async function todayCheckins(org: string, today: string): Promise<Checkin[]> {
  const { data } = await (await createClient()).from("kid_checkins").select(CHECKIN).eq("organization_id", org).eq("on_date", today).order("in_at");
  return (data ?? []) as Checkin[];
}

export async function kidHistory(kid: string): Promise<Checkin[]> {
  const { data } = await (await createClient()).from("kid_checkins").select(CHECKIN).eq("kid_id", kid).order("in_at", { ascending: false }).limit(12);
  return (data ?? []) as Checkin[];
}

/** O link de cada família, por criança, e se ela já ativou os avisos. */
export async function familyLinks(org: string): Promise<Map<string, { family: string; notified: boolean }>> {
  const { data } = await (await createClient()).rpc("kid_links", { p_org: org });
  return new Map(((data ?? []) as { kid_id: string; family: string; notified: boolean }[]).map((l) => [l.kid_id, l]));
}

export async function screenLink(org: string): Promise<string | null> {
  const { data } = await (await createClient()).rpc("kid_screen_link", { p_org: org });
  return data as string | null;
}
