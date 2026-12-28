import Link from "next/link";
import { notFound } from "next/navigation";
import { MessageForm } from "./form";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { getChurchInfo } from "@/lib/church-server";
import { MESSAGE_GROUPS } from "@/lib/messages";

export const metadata = { title: "Mensagens prontas" };

export default async function MensagensPage() {
  const me = await requireChurch();
  if (!me.isAdmin) notFound();
  const { messages } = await getChurchInfo();
  return (
    <>
      <PageHeader title="Mensagens prontas" description={<><Link href="/360/configuracoes" className="text-brand underline">Configurações</Link>. É o texto que já vem escrito quando alguém toca em mandar mensagem. A pessoa ainda pode mudar antes de enviar.</>} />
      <div className="grid grid-cols-1 items-start gap-5 xl:grid-cols-2">
        {MESSAGE_GROUPS.map((g) => (
          <Card key={g.group} title={g.group}>
            <ul className="-my-2 divide-y divide-line">{g.keys.map((k) => <li key={k}><MessageForm id={k} saved={messages[k] ?? null} /></li>)}</ul>
          </Card>
        ))}
      </div>
    </>
  );
}
