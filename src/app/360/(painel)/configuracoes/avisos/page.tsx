import Link from "next/link";
import { notFound } from "next/navigation";
import { NoticeSwitch } from "../notice-switch";
import { Card, Notice, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { NOTICES } from "@/lib/notices";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Avisos do sistema" };

export default async function AvisosPage() {
  const me = await requireChurch();
  if (!me.isAdmin) notFound();
  const { data, error } = await (await createClient()).from("notices_off").select("kind").eq("organization_id", me.org.id);
  const off = new Set((data ?? []).map((r) => r.kind as string));
  return (
    <>
      <PageHeader title="Avisos do sistema" description={<><Link href="/360/configuracoes" className="text-brand underline">Configurações</Link>. O que você desligar aqui deixa de sair para todo mundo. Cada pessoa também precisa ativar os lembretes no próprio celular.</>} />
      {error ? <Notice tone="bad">Não foi possível carregar os avisos agora. Tente de novo em instantes.</Notice> : NOTICES.map((g) => (
        <Card key={g.group} title={g.group}>
          <ul className="divide-y divide-line">
            {g.items.map((i) => <li key={i.kind} className="py-1"><NoticeSwitch kind={i.kind} label={i.label} who={i.who} on={!off.has(i.kind)} /></li>)}
          </ul>
        </Card>
      ))}
    </>
  );
}
