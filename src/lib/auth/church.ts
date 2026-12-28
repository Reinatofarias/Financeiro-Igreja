import "server-only";
import { cache } from "react";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { getClaims, getContext, getMfaPending, type Organization, type Role } from "@/lib/auth/context";

export type GrantLevel = "pastor" | "supervisor_arcas" | "lider_arca" | "lider_setor";

export const LEVEL_LABEL: Record<GrantLevel, string> = {
  pastor: "Pastor(a)",
  supervisor_arcas: "Supervisor de arcas",
  lider_arca: "Líder de arca",
  lider_setor: "Líder de setor",
};

export type Grant = { level: GrantLevel; sector_id: string | null; ark_id: string | null };

export type ChurchContext = {
  userId: string;
  name: string;
  org: Pick<Organization, "id" | "name" | "timezone">;
  /** Perfil no financeiro, quando a pessoa tem um. */
  financeRole: Role | null;
  /** Administrador com a verificação em duas etapas em dia. */
  isAdmin: boolean;
  /** Cuida da igreja inteira: administrador ou pastor. */
  oversees: boolean;
  /** Falta o código das duas etapas: o banco recusa ler e gravar pessoas. */
  needsMfa: boolean;
  grants: Grant[];
  isLeader: boolean;
  leadsSector: (id: string) => boolean;
  leadsArk: (id: string) => boolean;
  /** Falso enquanto a migração do Proclamai360 não foi aplicada no Supabase. */
  ready: boolean;
};

/** Quem está usando e do que cuida. As telas usam isto para montar o menu; quem protege os dados é o RLS. */
export const getChurch = cache(async (): Promise<ChurchContext | null> => {
  const claims = await getClaims();
  if (!claims?.sub) return null;
  const supabase = await createClient();
  const [finance, needsMfa, { data, error }] = await Promise.all([
    getContext(),
    getMfaPending(),
    supabase
      .from("access_grants")
      .select("level, sector_id, ark_id, organization:organizations(id, name, timezone), person:people(full_name)")
      .eq("user_id", claims.sub)
      .is("revoked_at", null),
  ]);
  if (error) console.error("acessos do Proclamai360 indisponíveis", error.code);
  const rows = (data ?? []) as unknown as (Grant & { organization: ChurchContext["org"] | null; person: { full_name: string } | null })[];
  const org = finance?.org ?? rows[0]?.organization;
  if (!org) return null;

  const grants = rows.map(({ level, sector_id, ark_id }) => ({ level, sector_id, ark_id }));
  const isAdmin = finance?.can.admin ?? false;
  const oversees = isAdmin || (!needsMfa && grants.some((g) => g.level === "pastor"));
  const supervisor = grants.some((g) => g.level === "supervisor_arcas");
  return {
    userId: claims.sub,
    name: rows[0]?.person?.full_name ?? finance?.name ?? String(claims.email ?? ""),
    org,
    financeRole: finance?.role ?? null,
    isAdmin,
    oversees,
    needsMfa,
    grants,
    isLeader: grants.length > 0,
    leadsSector: (id) => oversees || grants.some((g) => g.sector_id === id),
    leadsArk: (id) => oversees || supervisor || grants.some((g) => g.ark_id === id),
    ready: !error,
  };
});

/** Qualquer pessoa com acesso, inclusive quem é só do financeiro. */
export async function requireMember(): Promise<ChurchContext> {
  const claims = await getClaims();
  if (!claims) redirect("/360/login");
  if (claims.user_metadata?.must_change_password) redirect("/360/redefinir-senha");
  const church = await getChurch();
  if (!church) redirect("/360/inicio");
  if (church.needsMfa) redirect("/360/mfa");
  return church;
}

/** Quem cuida de pessoas: líder, pastor ou administrador. */
export async function requireChurch(): Promise<ChurchContext> {
  const church = await requireMember();
  // Quem é só do financeiro não tem o que fazer aqui.
  if (!church.isLeader && church.financeRole !== "admin") redirect("/financeiro");
  return church;
}
