import Link from "next/link";
import { requireContext, ROLE_LABEL } from "@/lib/auth/context";
import { Notice } from "@/components/ui";
import type { NavGroup } from "@/components/nav-links";
import { Shell } from "@/components/shell";
import { getChurch } from "@/lib/auth/church";

export default async function AppLayout({ children }: { children: React.ReactNode }) {
  const ctx = await requireContext();
  const church = await getChurch();
  const manages = church?.isAdmin || church?.isLeader;
  const groups: NavGroup[] = [
    ...(manages ? [{ label: "Proclamai360", items: [{ href: "/360/painel", label: "Voltar à gestão", icon: "turn" as const }] }] : []),
    {
      label: "Dia a dia",
      items: [
        { href: "/financeiro", label: "Visão geral", icon: "home", exact: true, tab: "Início" },
        { href: "/financeiro/lancamentos", label: "Lançamentos", icon: "list", tab: "Lançamentos" },
        { href: "/financeiro/contas", label: "Contas e saldos", icon: "wallet", tab: "Contas" },
        { href: "/financeiro/caixa", label: "Caixa físico", icon: "cash", tab: "Caixa" },
        { href: "/financeiro/contas-a-pagar", label: "Contas a pagar", icon: "calendar" },
        ...(ctx.can.seeStatements ? [{ href: "/financeiro/conciliacao", label: "Conciliação", icon: "check" as const }] : []),
      ],
    },
    {
      label: "Análise",
      items: [
        { href: "/financeiro/relatorios", label: "Relatórios", icon: "chart" },
        { href: "/financeiro/orcamento", label: "Orçamento", icon: "target" },
      ],
    },
    {
      label: "Gestão",
      items: [
        { href: "/financeiro/fechamento", label: "Fechamento", icon: "lock" },
        { href: "/financeiro/cadastros", label: "Cadastros", icon: "tags" },
        ...(ctx.can.seeDonors ? [{ href: "/financeiro/doadores", label: "Doadores", icon: "heart" as const }] : []),
        ...(ctx.role === "admin" || ctx.role === "tesoureiro" ? [{ href: "/financeiro/configuracoes", label: "Configurações", icon: "gear" as const }] : []),
        ...(ctx.can.seeAudit ? [{ href: "/financeiro/auditoria", label: "Auditoria", icon: "shield" as const }] : []),
      ],
    },
  ];

  return (
    <Shell area="Financeiro" groups={groups} userName={ctx.name} userRole={ROLE_LABEL[ctx.role]}>
      {ctx.org.is_demo && <Notice tone="info">Ambiente com dados demonstrativos. Nada aqui representa movimentação real.</Notice>}
      {ctx.needsMfa && (
        <Notice>
          Seu perfil precisa da verificação em duas etapas para lançar, alterar ou ver dados restritos.{" "}
          <Link href="/360/mfa" className="font-medium underline">
            Ativar agora
          </Link>
        </Notice>
      )}
      {children}
    </Shell>
  );
}
