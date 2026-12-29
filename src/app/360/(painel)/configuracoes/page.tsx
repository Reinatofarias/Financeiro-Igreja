import Link from "next/link";
import { InstallApp } from "@/components/install-tip";
import { Reminders } from "@/components/reminders";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Configurações" };

const AREAS = [
  { href: "/360/configuracoes/igreja", name: "Dados da igreja", detail: "Nome, contato, endereço, logo e cor." },
  { href: "/360/configuracoes/acessos", name: "Quem vê o quê", detail: "O que cada nível enxerga no sistema e quem está em cada um." },
  { href: "/360/usuarios", name: "Usuários", detail: "Criar um acesso, recriar a entrada de alguém ou retirar." },
  { href: "/360/configuracoes/arcas-e-setores", name: "Arcas e setores", detail: "Criar, renomear, desativar ou reativar." },
  { href: "/360/configuracoes/unidades", name: "Unidades", detail: "A sede e as congregações, cada uma com as suas pessoas, arcas e setores." },
  { href: "/360/configuracoes/avisos", name: "Avisos do sistema", detail: "Escolher quais avisos a igreja manda, e a quem." },
  { href: "/360/configuracoes/saude", name: "Erros do sistema", detail: "O que falhou, onde e quantas vezes." },
  { href: "/360/configuracoes/mensagens", name: "Mensagens prontas", detail: "O texto do WhatsApp para visitantes, arcas, escalas, eventos e Kids." },
  { href: "/financeiro/configuracoes", name: "Financeiro", detail: "Perfis do financeiro, aprovação de despesas e fechamento." },
];

export default async function ConfiguracoesPage() {
  const me = await requireChurch();
  return (
    <>
      <PageHeader title="Configurações" description="O aplicativo e os lembretes são de cada aparelho." />
      <div className="grid gap-3 sm:grid-cols-2">
        <Card title="Aplicativo"><InstallApp /></Card>
        <Card title="Lembretes neste aparelho"><Reminders /></Card>
      </div>
      {me.isAdmin && (
        <section className="space-y-3">
          <div>
            <h2 className="text-base font-semibold">Configurações da igreja</h2>
            <p className="text-sm text-muted">Só os administradores veem esta parte.</p>
          </div>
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
        </section>
      )}
    </>
  );
}
