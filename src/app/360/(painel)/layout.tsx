import { teaches } from "./ensinai/data";
import { servesKids } from "./kids/data";
import { levelLabel, requireChurch } from "@/lib/auth/church";
import { ROLE_LABEL } from "@/lib/auth/context";
import type { NavGroup } from "@/components/nav-links";
import { Shell } from "@/components/shell";
import { Notice } from "@/components/ui";

export default async function GestaoLayout({ children }: { children: React.ReactNode }) {
  const me = await requireChurch();
  const has = (...levels: string[]) => me.oversees || me.grants.some((g) => levels.includes(g.level));
  const [leadsSector, leadsArk] = [has("lider_setor"), has("lider_arca", "supervisor_arcas")];
  const [kids, ensinai] = me.ready ? await Promise.all([servesKids(me), teaches(me)]) : [false, false];
  const groups: NavGroup[] = [
    {
      label: "Igreja",
      items: [
        { href: "/360/painel", label: "Início", icon: "home", exact: true, tab: "Início" },
        ...(leadsSector ? [{ href: "/360/escalas", label: "Escalas", icon: "calendar" as const, tab: "Escalas" }] : []),
        { href: "/360/pessoas", label: "Pessoas", icon: "people", tab: "Pessoas" },
        ...(me.oversees ? [{ href: "/360/relatorio", label: "Relatório do mês", icon: "chart" as const }] : []),
        { href: "/360/visitantes", label: "Visitantes", icon: "heart" },
        ...(leadsSector ? [{ href: "/360/eventos", label: "Eventos", icon: "ticket" as const }] : []),
        ...(kids ? [{ href: "/360/kids", label: "Kids", icon: "smile" as const }] : []),
        ...(ensinai ? [{ href: "/360/ensinai", label: "Ensinai", icon: "book" as const }] : []),
        // No celular cabem cinco itens embaixo: quem cuida de setor e de arca acha Setores em "Mais".
        ...(leadsSector ? [{ href: "/360/setores", label: "Setores", icon: "grid" as const, tab: leadsArk ? undefined : "Setores" }] : []),
        ...(leadsArk ? [{ href: "/360/arcas", label: "Arcas", icon: "ark" as const, tab: "Arcas" }] : []),
      ],
    },
    ...(me.isAdmin || me.financeRole
      ? [
          {
            label: "Administração",
            items: [
              ...(me.financeRole ? [{ href: "/financeiro", label: "Financeiro", icon: "wallet" as const }] : []),
              ...(me.isAdmin ? [{ href: "/360/usuarios", label: "Usuários", icon: "key" as const }] : []),
            ],
          },
        ]
      : []),
    { label: "Sistema", items: [{ href: "/360/configuracoes", label: "Configurações", icon: "gear" }] },
  ];
  const role = me.financeRole === "admin" ? ROLE_LABEL.admin : [...new Set(me.grants.map((g) => levelLabel(g)))].join(", ");
  return (
    <Shell area="Gestão da igreja" groups={groups} search userName={me.name} userRole={role} units={me.units} unit={me.unit} mayDelete={me.mayDelete}>
      {me.ready ? (
        children
      ) : (
        <Notice>
          Falta atualizar o banco de dados para abrir a gestão. No Supabase, rode o arquivo <strong>20261227001200_proclamai360_base.sql</strong> no SQL Editor. O financeiro continua funcionando normalmente.
        </Notice>
      )}
    </Shell>
  );
}
