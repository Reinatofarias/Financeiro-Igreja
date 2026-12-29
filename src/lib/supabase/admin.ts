import "server-only";
import { createClient } from "@supabase/supabase-js";
import { env } from "@/lib/env";

/**
 * Cliente com a chave service_role. Ignora o RLS, então só deve ser usado depois de
 * conferir explicitamente, com o cliente da pessoa, que ela tem permissão para a ação.
 * As páginas sem login (cadastro, evento, ingresso, curso e portal do aluno) só chamam funções do banco feitas para elas.
 * `unit` diz ao banco em qual unidade da igreja o cadastro nasce.
 * Uso atual: criar logins, sincronizar extratos, mandar os lembretes no celular e as páginas sem login.
 */
export function createAdminClient(unit?: string) {
  return createClient(env.supabaseUrl(), env.supabaseServiceRoleKey(), {
    global: { headers: unit ? { "x-unit": unit } : {} },
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
