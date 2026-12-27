import "server-only";
import { createAdminClient } from "@/lib/supabase/admin";

/** Senha provisória legível (sem 0/O, 1/l), mostrada uma única vez para o administrador repassar. */
function temporaryPassword() {
  const alphabet = "abcdefghjkmnpqrstuvwxyz23456789";
  const bytes = crypto.getRandomValues(new Uint8Array(12));
  const chars = Array.from(bytes, (b) => alphabet[b % alphabet.length]).join("");
  return `${chars.slice(0, 4)}-${chars.slice(4, 8)}-${chars.slice(8)}`;
}

export type NewLogin = { userId: string; password: string } | { exists: true } | { error: string };

/**
 * Cria o login já confirmado, com senha provisória. Usa a chave de serviço, então só chame
 * depois de o banco confirmar, com a sessão da pessoa, que ela é administradora.
 */
export async function createLogin(name: string, email: string): Promise<NewLogin> {
  let admin;
  try {
    admin = createAdminClient();
  } catch {
    return { error: "Falta a chave de serviço do Supabase na Vercel para criar o login." };
  }
  const password = temporaryPassword();
  const { data, error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: name, must_change_password: true },
  });
  if (error || !data.user) {
    if (error?.code === "email_exists" || /already/i.test(error?.message ?? "")) return { exists: true };
    console.error("criar login falhou", error?.status, error?.code);
    return { error: "Não foi possível criar o login agora. Tente de novo em instantes." };
  }
  return { userId: data.user.id, password };
}
