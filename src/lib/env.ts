import "server-only";

function required(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Variável de ambiente ausente: ${name}. Veja .env.example.`);
  return value;
}

export const env: Record<"supabaseUrl" | "supabaseAnonKey" | "supabaseServiceRoleKey" | "siteUrl" | "churchUrl", () => string> = {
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
  /**
   * Endereço que vai nas mensagens para a igreja: o do site, que encaminha /360 para cá.
   * O siteUrl continua nos e-mails do Supabase, que só aceitam endereços cadastrados lá.
   */
  churchUrl: () =>
    process.env.VERCEL_ENV === "production" ? `${(process.env.CHURCH_SITE_URL ?? "https://comunidadeproclamai.vercel.app").replace(/\/+$/, "")}/360` : env.siteUrl(),
};
