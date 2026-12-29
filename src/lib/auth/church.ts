import "server-only";
import { cache } from "react";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { createClient, UNIT_COOKIE } from "@/lib/supabase/server";
import { getClaims, getContext, getMfaPending, type Organization, type Role } from "@/lib/auth/context";

export type GrantLevel = "pastor" | "supervisor_arcas" | "lider_arca" | "lider_setor";

export const LEVEL_LABEL: Record<GrantLevel, string> = {
  pastor: "Pastor(a)",
  supervisor_arcas: "Supervisor de arcas",
  lider_arca: "Líder de arca",
  lider_setor: "Líder de setor",
};

export type PastorRank = "presidente" | "local" | "auxiliar";
export const PASTOR_LABEL: Record<PastorRank, string> = { presidente: "Pastor(a) presidente", local: "Pastor(a) local", auxiliar: "Pastor(a) auxiliar" };

export type Grant = { level: GrantLevel; pastor_rank: PastorRank | null; unit_id: string | null; sector_id: string | null; ark_id: string | null };
export const levelLabel = (g: Pick<Grant, "level" | "pastor_rank">) => (g.pastor_rank ? PASTOR_LABEL[g.pastor_rank] : LEVEL_LABEL[g.level]);

export type ChurchContext = {
  userId: string;
  name: string;
  org: Pick<Organization, "id" | "name" | "timezone">;
  /** Perfil no financeiro, quando a pessoa tem um. */
  financeRole: Role | null;
  /** Administrador com a verificação em duas etapas em dia. */
  isAdmin: boolean;
  /** Cuida de todas as pessoas, arcas e setores que vê: administrador ou pastor. O banco limita à unidade de cada um. */
  oversees: boolean;
  /** Cuida de todas as unidades: administrador ou pastor presidente. */
  wholeChurch: boolean;
  /** Falso só para quem é apenas pastor auxiliar: acompanha tudo, mas não exclui. */
  mayDelete: boolean;
  /** Unidades abertas que a pessoa vê, a sede primeiro. */
  units: { id: string; name: string }[];
  /** A unidade escolhida no alto da tela, ou nulo para todas. */
  unit: string | null;
  /** Falta escolher a unidade para criar um cadastro. */
  mustChooseUnit: boolean;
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
  const chosen = (await cookies()).get(UNIT_COOKIE)?.value ?? null;
  const [finance, needsMfa, { data, error }, open] = await Promise.all([
    getContext(),
    getMfaPending(),
    supabase
      .from("access_grants")
      .select("level, pastor_rank, unit_id, sector_id, ark_id, organization:organizations(id, name, timezone), person:people(full_name)")
      .eq("user_id", claims.sub)
      .is("revoked_at", null),
    supabase.from("units").select("id, name, organization_id").eq("is_active", true).order("kind", { ascending: false }).order("created_at"),
  ]);
  if (error) console.error("acessos do Proclamai360 indisponíveis", error.code);
  const rows = (data ?? []) as unknown as (Grant & { organization: ChurchContext["org"] | null; person: { full_name: string } | null })[];
  const org = finance?.org ?? rows[0]?.organization;
  if (!org) return null;

  const grants = rows.map(({ level, pastor_rank, unit_id, sector_id, ark_id }) => ({ level, pastor_rank, unit_id, sector_id, ark_id }));
  const isAdmin = finance?.can.admin ?? false;
  const oversees = isAdmin || (!needsMfa && grants.some((g) => g.level === "pastor"));
  const everyUnit = isAdmin || grants.some((g) => !g.unit_id);
  const units = (open.data ?? []).filter((u) => u.organization_id === org.id && (everyUnit || grants.some((g) => g.unit_id === u.id))).map(({ id, name }) => ({ id, name }));
  const supervisor = grants.some((g) => g.level === "supervisor_arcas");
  return {
    userId: claims.sub,
    name: rows[0]?.person?.full_name ?? finance?.name ?? String(claims.email ?? ""),
    org,
    financeRole: finance?.role ?? null,
    isAdmin,
    oversees,
    wholeChurch: isAdmin || (oversees && grants.some((g) => g.pastor_rank === "presidente")),
    mayDelete: isAdmin || grants.some((g) => g.pastor_rank !== "auxiliar"),
    units,
    unit: chosen,
    mustChooseUnit: units.length > 1 && !chosen,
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
  // A escolha guardada no aparelho pode ser de outra pessoa, ou de uma unidade que foi desativada.
  if (church.unit && !church.units.some((u) => u.id === church.unit)) redirect("/360/unidade");
  return church;
}

/** Quem cuida de pessoas: líder, pastor ou administrador. */
export async function requireChurch(): Promise<ChurchContext> {
  const church = await requireMember();
  // Quem é só do financeiro não tem o que fazer aqui.
  if (!church.isLeader && church.financeRole !== "admin") redirect("/financeiro");
  return church;
}
