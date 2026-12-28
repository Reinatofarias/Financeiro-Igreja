"use server";

import { revalidatePath } from "next/cache";
import { requireChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

export async function resolveErrors(): Promise<ActionState> {
  const me = await requireChurch();
  const { error } = await (await createClient()).rpc("resolve_errors", { p_org: me.org.id });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/360/configuracoes/saude");
  return { ok: true, message: "" };
}
