import "server-only";
import { BASE_PATH } from "@/lib/base-path";

function required(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Variável de ambiente ausente: ${name}. Veja .env.example.`);
  return value;
}

export const env = {
  supabaseUrl: () => required("NEXT_PUBLIC_SUPABASE_URL"),
  supabaseAnonKey: () => required("NEXT_PUBLIC_SUPABASE_ANON_KEY"),
  /** Só no servidor. Nunca exponha no navegador. */
  supabaseServiceRoleKey: () => required("SUPABASE_SERVICE_ROLE_KEY"),
  /** Endereço completo do sistema, já com /financeiro. Aceita a variável com ou sem o caminho. */
  siteUrl: () => {
    const url =
      process.env.NEXT_PUBLIC_SITE_URL ??
      (process.env.VERCEL_PROJECT_PRODUCTION_URL ? `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}` : "http://localhost:3000");
    const base = url.replace(/\/+$/, "");
    return base.endsWith(BASE_PATH) ? base : `${base}${BASE_PATH}`;
  },
};
