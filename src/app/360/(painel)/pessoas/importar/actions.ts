"use server";

import { revalidatePath } from "next/cache";
import { z } from "zod";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError } from "@/lib/errors";
import { IMPORT_LIMIT } from "@/lib/people-import";
import { createClient } from "@/lib/supabase/server";

export type LineStatus = { line: number; status: "nova" | "repetida" | "problema"; reason: string | null };
export type ImportResult = { ok: true; lines: LineStatus[] } | { ok: false; message: string };

const text = z.string().max(300);
const people = z.array(z.object({ name: text, phone: text, email: text, birth: text, kind: text, guardian_name: text, guardian_phone: text, sector: z.union([z.literal(""), z.uuid()]), ark: z.union([z.literal(""), z.uuid()]) })).min(1).max(IMPORT_LIMIT);

/** Confere cada linha no banco e, com `save`, cadastra as novas. */
export async function importPeople(list: unknown, consent: boolean, save: boolean): Promise<ImportResult> {
  const me = await requireChurch();
  const p = people.safeParse(list);
  if (!p.success) return { ok: false, message: "Não foi possível ler a planilha. Confira se cada pessoa está em uma linha." };
  const { data, error } = await (await createClient()).rpc("import_people", { p_org: me.org.id, p_people: p.data, p_consent: consent === true, p_save: save === true });
  if (error) return { ok: false, message: friendlyError(error) };
  if (save) revalidatePath("/360", "layout");
  return { ok: true, lines: data as LineStatus[] };
}
