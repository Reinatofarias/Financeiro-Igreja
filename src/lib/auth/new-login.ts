import "server-only";
import { env } from "@/lib/env";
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

/**
 * Para quem perdeu o celular ou a senha: tira o autenticador e troca a senha por uma provisória.
 * Trocar a senha também encerra as sessões abertas. Mesma regra de createLogin: só depois de o banco
 * confirmar que quem pediu é administrador e que a pessoa tem acesso a esta igreja.
 */
export async function resetLogin(userId: string): Promise<{ email: string; password: string } | { error: string }> {
  const failed = { error: "Não foi possível recriar a entrada agora. Tente de novo em instantes." };
  let admin;
  try {
    admin = createAdminClient();
  } catch {
    return { error: "Falta a chave de serviço do Supabase na Vercel para recriar a entrada." };
  }
  // Primeiro a senha: se algo falhar no meio, ninguém fica com a senha antiga e sem autenticador.
  const password = temporaryPassword();
  const { data, error } = await admin.auth.admin.updateUserById(userId, { password, user_metadata: { must_change_password: true } });
  if (error || !data.user) {
    console.error("recriar entrada: senha", error?.status, error?.code);
    return failed;
  }
  const { data: list, error: listError } = await admin.auth.admin.mfa.listFactors({ userId });
  const removed = await Promise.all((list?.factors ?? []).map((f) => admin.auth.admin.mfa.deleteFactor({ id: f.id, userId })));
  const factorError = listError ?? removed.find((r) => r.error)?.error;
  if (factorError) {
    console.error("recriar entrada: autenticador", factorError.status, factorError.code);
    return failed;
  }
  return { email: data.user.email ?? "", password };
}

/**
 * Manda por e-mail o link para a pessoa criar a senha. O modelo "Reset password" do Supabase muda o texto
 * para boas-vindas enquanto must_change_password estiver ligado. A senha provisória nunca vai por e-mail.
 * Se falhar, o administrador ainda tem os dados na tela para repassar.
 */
export async function emailAccess(email: string): Promise<boolean> {
  try {
    const { error } = await createAdminClient().auth.resetPasswordForEmail(email, { redirectTo: `${env.churchUrl()}/auth/confirm?next=/redefinir-senha` });
    if (error) console.error("e-mail de acesso não saiu", error.status, error.code);
    return !error;
  } catch {
    return false;
  }
}
