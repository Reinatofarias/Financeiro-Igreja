import Link from "next/link";
import { notFound } from "next/navigation";
import { PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Configurações" };

const AREAS = [
  { href: "/360/configuracoes/acessos", name: "Quem vê o quê", detail: "O que cada nível enxerga no sistema e quem está em cada um." },
  { href: "/360/usuarios", name: "Usuários", detail: "Criar um acesso, recriar a entrada de alguém ou retirar." },
  { href: "/360/configuracoes/arcas-e-setores", name: "Arcas e setores", detail: "Criar, renomear, desativar ou reativar." },
  { href: "/financeiro/configuracoes", name: "Dados da igreja e financeiro", detail: "Nome, CNPJ, perfis do financeiro e aprovação de despesas." },
];

export default async function ConfiguracoesPage() {
  const me = await requireChurch();
  if (!me.isAdmin) notFound();
  return (
    <>
      <PageHeader title="Configurações" description="Só os administradores abrem esta área." />
      <ul className="grid gap-3 sm:grid-cols-2">
        {AREAS.map((a) => (
          <li key={a.href}>
            <Link href={a.href} className="flex h-full flex-col rounded-xl border border-line bg-surface p-5 transition hover:border-brand/40 hover:shadow-sm">
              <span className="text-base font-semibold tracking-tight">{a.name}</span>
              <span className="mt-1 text-sm text-muted">{a.detail}</span>
            </Link>
          </li>
        ))}
      </ul>
    </>
  );
}
