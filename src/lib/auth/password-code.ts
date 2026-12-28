import "server-only";
import type { createClient } from "@/lib/supabase/server";

/** A pessoa tem autenticador ativo e ainda não digitou o código nesta sessão. */
export async function passwordNeedsCode(supabase: Awaited<ReturnType<typeof createClient>>) {
  const { data } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
  return data?.nextLevel === "aal2" && data.currentLevel !== "aal2";
}
