import "server-only";

function required(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Variável de ambiente ausente: ${name}. Veja .env.example.`);
  return value;
}

export const env: Record<"supabaseUrl" | "supabaseAnonKey" | "supabaseServiceRoleKey" | "siteUrl" | "churchUrl" | "mailFrom", () => string> = {
  supabaseUrl: () => required("NEXT_PUBLIC_SUPABASE_URL"),
  supabaseAnonKey: () => required("NEXT_PUBLIC_SUPABASE_ANON_KEY"),
  /** Só no servidor. Nunca exponha no navegador. */
  supabaseServiceRoleKey: () => required("SUPABASE_SERVICE_ROLE_KEY"),
  /** Endereço de entrada do Proclamai360. Aceita a variável com ou sem caminho no fim. */
  siteUrl: () => {
    const url =
      process.env.NEXT_PUBLIC_SITE_URL ??
      (process.env.VERCEL_PROJECT_PRODUCTION_URL ? `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}` : "http://localhost:3000");
    return `${url.replace(/\/+$/, "").replace(/\/(financeiro|360)$/, "")}/360`;
  },
  /** Remetente dos e-mails. O domínio precisa estar verificado no Resend. */
  mailFrom: () => process.env.CHURCH_EMAIL_FROM || "nao-responda@comunidadeproclamai.com.br",
  /**
   * Endereço que vai nas mensagens e nos e-mails: o do site da igreja, que encaminha /360 para cá.
   * Precisa estar nas Redirect URLs do Supabase.
   */
  churchUrl: () =>
    process.env.VERCEL_ENV === "production" ? `${(process.env.CHURCH_SITE_URL ?? "https://comunidadeproclamai.com.br").replace(/\/+$/, "")}/360` : env.siteUrl(),
};
