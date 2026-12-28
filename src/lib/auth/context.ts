import "server-only";
import { cache } from "react";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

export type Role = "admin" | "tesoureiro" | "operador" | "aprovador" | "auditor" | "lideranca";

export const ROLE_LABEL: Record<Role, string> = {
  admin: "Administrador",
  tesoureiro: "Tesoureiro",
  operador: "Operador financeiro",
  aprovador: "Aprovador",
  auditor: "Conselho fiscal / auditor",
  lideranca: "Liderança",
};

export type Organization = {
  id: string;
  name: string;
  legal_name: string | null;
  document: string | null;
  timezone: string;
  logo_path: string | null;
  require_mfa: boolean;
  is_demo: boolean;
  approval_threshold_cents: number | null;
};

export type AppContext = {
  userId: string;
  email: string;
  name: string;
  role: Role;
  org: Organization;
  aal: "aal1" | "aal2";
  can: {
    operate: boolean; // lançar receitas, despesas, transferências, caixa
    manage: boolean; // cadastros, estornos, períodos
    admin: boolean; // membros e configurações
    verifyCash: boolean;
    approve: boolean; // aprovar ou recusar despesas
    seeDonors: boolean;
    seeAudit: boolean;
    seeStatements: boolean; // linhas do extrato trazem o nome de quem fez o Pix
  };
  /** Falta o código das duas etapas: o banco recusa a escrita. */
  needsMfa: boolean;
};

/** Claims do JWT, conferidas uma vez por requisição (layout, página e ações reaproveitam). */
export const getClaims = cache(async () => {
  const supabase = await createClient();
  const { data } = await supabase.auth.getClaims();
  return data?.claims ?? null;
});

/**
 * Falta o código das duas etapas? Vale para quem ativou o autenticador e para o administrador, que é obrigado a ativar.
 * Quem responde é o banco, com a mesma regra que protege os dados. Na dúvida, pede o código.
 */
export const getMfaPending = cache(async (): Promise<boolean> => {
  const claims = await getClaims();
  if (claims?.aal === "aal2") return false;
  const supabase = await createClient();
  const { data, error } = await supabase.rpc("my_mfa_pending");
  if (error) console.error("consulta das duas etapas falhou", error.code);
  return error ? true : Boolean(data);
});

/** Sessão + vínculo de quem está usando. Lê o JWT e o banco a cada requisição (sem cache entre requisições). */
export const getContext = cache(async (): Promise<AppContext | null> => {
  const claims = await getClaims();
  if (!claims?.sub) return null;

  // Vínculo e perfil em paralelo: uma ida ao banco em vez de duas em sequência.
  const supabase = await createClient();
  const [{ data: membership }, { data: profile }, needsMfa] = await Promise.all([
    supabase
      .from("memberships")
      .select("role, organization:organizations(id, name, legal_name, document, timezone, logo_path, require_mfa, is_demo, approval_threshold_cents)")
      .eq("user_id", claims.sub)
      .eq("is_active", true)
      .limit(1)
      .maybeSingle(),
    supabase.from("profiles").select("full_name").eq("id", claims.sub).maybeSingle(),
    getMfaPending(),
  ]);

  if (!membership?.organization) return null;
  const org = membership.organization as unknown as Organization;
  const role = membership.role as Role;

  const aal = (claims.aal === "aal2" ? "aal2" : "aal1") as "aal1" | "aal2";
  const is = (...roles: Role[]) => roles.includes(role);

  return {
    userId: claims.sub,
    email: String(claims.email ?? ""),
    name: profile?.full_name || String(claims.email ?? ""),
    role,
    org,
    aal,
    needsMfa,
    can: {
      operate: is("admin", "tesoureiro", "operador") && !needsMfa,
      manage: is("admin", "tesoureiro") && !needsMfa,
      admin: is("admin") && !needsMfa,
      verifyCash: is("admin", "tesoureiro", "aprovador") && !needsMfa,
      approve: is("admin", "tesoureiro", "aprovador") && !needsMfa,
      seeDonors: is("admin", "tesoureiro", "auditor") && !needsMfa,
      seeAudit: is("admin", "tesoureiro", "auditor") && !needsMfa,
      seeStatements: is("admin", "tesoureiro", "operador", "auditor") && !needsMfa,
    },
  };
});

/** Exige login e vínculo; sem vínculo, vai para a criação da igreja / aceite de convite. */
export async function requireContext(): Promise<AppContext> {
  const claims = await getClaims();
  if (!claims) redirect("/360/login");
  if (claims.user_metadata?.must_change_password) redirect("/360/redefinir-senha");
  const ctx = await getContext();
  if (!ctx) redirect("/360/inicio");
  if (ctx.needsMfa) redirect("/360/mfa");
  return ctx;
}
