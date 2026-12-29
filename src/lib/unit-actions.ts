"use server";

import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { requireChurch } from "@/lib/auth/church";
import { UNIT_COOKIE } from "@/lib/supabase/server";

/** Guarda a unidade que a pessoa quer ver. Vazio mostra todas as que ela pode ver. */
export async function chooseUnit(id: string): Promise<void> {
  const me = await requireChurch();
  const store = await cookies();
  if (me.units.some((u) => u.id === id)) store.set(UNIT_COOKIE, id, { httpOnly: true, sameSite: "lax", secure: process.env.NODE_ENV === "production", path: "/", maxAge: 31_536_000 });
  else store.delete(UNIT_COOKIE);
  revalidatePath("/360", "layout");
}
