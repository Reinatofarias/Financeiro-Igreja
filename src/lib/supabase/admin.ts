import "server-only";
import { createClient } from "@supabase/supabase-js";
import { env } from "@/lib/env";

/**
 * Cliente com a chave service_role. Ignora o RLS, então só deve ser usado depois de
 * conferir explicitamente, com o cliente da pessoa, que ela tem permissão para a ação.
 * As páginas sem login (cadastro, evento, ingresso, curso e portal do aluno) só chamam funções do banco feitas para elas.
 * Uso atual: criar logins, sincronizar extratos, mandar os lembretes no celular e as páginas sem login.
 */
export function createAdminClient() {
  return createClient(env.supabaseUrl(), env.supabaseServiceRoleKey(), {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
