import "server-only";
import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { env } from "@/lib/env";

export const UNIT_COOKIE = "unidade";

/**
 * Cliente com a sessão de quem está usando: todas as consultas passam pelo RLS.
 * A unidade escolhida no alto da tela vai no cabeçalho, e o banco mostra só ela. Com `wholeChurch`, a escolha é ignorada.
 */
export async function createClient({ wholeChurch = false } = {}) {
  const cookieStore = await cookies();
  const unit = wholeChurch ? undefined : cookieStore.get(UNIT_COOKIE)?.value;
  return createServerClient(env.supabaseUrl(), env.supabaseAnonKey(), {
    global: { headers: unit ? { "x-unit": unit } : {} },
    cookies: {
      getAll() {
        return cookieStore.getAll();
      },
      setAll(cookiesToSet) {
        try {
          cookiesToSet.forEach(({ name, value, options }) => cookieStore.set(name, value, options));
        } catch {
          // Chamado de um Server Component: o proxy cuida da renovação da sessão.
        }
      },
    },
  });
}
