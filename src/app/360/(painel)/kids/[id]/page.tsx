import { notFound } from "next/navigation";
import { z } from "zod";
import { familyLinks, getKid, kidHistory } from "../data";
import { DeleteKid, FamilyLink, KidForm } from "../forms";
import { ButtonLink, Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { formatDateBR, todayIn } from "@/lib/dates";
import { DeleteItem } from "@/components/delete-item";
import { env } from "@/lib/env";
import { ageLabel } from "@/lib/kids";

export const metadata = { title: "Criança" };

export default async function CriancaPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { id } = await params;
  const kid = z.uuid().safeParse(id).success ? await getKid(id) : null; // o RLS só devolve para quem cuida do Kids
  if (!kid) notFound();
  const [history, links] = await Promise.all([kidHistory(id), familyLinks(me.org.id)]);
  const link = links.get(id);
  const today = todayIn(me.org.timezone);
  const hour = (iso: string) => new Intl.DateTimeFormat("pt-BR", { hour: "2-digit", minute: "2-digit", timeZone: me.org.timezone }).format(new Date(iso));
  return (
    <>
      <PageHeader title={kid.full_name} description={ageLabel(kid.birth_date, today)} actions={<ButtonLink href="/360/kids" variant="secondary">Voltar ao Kids</ButtonLink>} />
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
        <Card title="Cadastro"><KidForm kid={kid} today={today} /></Card>
        <div className="space-y-5">
          {link && <Card title="Celular dos pais"><FamilyLink kid={kid} link={`${env.churchUrl()}/familia/${link.family}`} notified={link.notified} /></Card>}
          <Card title="Últimas vindas">
            {history.length ? (
              <ul className="-my-2 divide-y divide-line text-sm">
                {history.map((c) => (
                  <li key={c.id} className="flex items-start justify-between gap-3 py-2">
                    <div>
                    <p><strong className="font-medium">{formatDateBR(c.on_date)}</strong>, {hour(c.in_at)}{c.out_at ? (c.on_date === todayIn(me.org.timezone, new Date(c.out_at)) ? ` às ${hour(c.out_at)}` : "") : ", ainda na sala"}</p>
                    {c.out_note && <p className="text-muted">{c.out_note}</p>}
                    </div>
                    <DeleteItem type="entrada_kids" id={c.id} name={`vinda de ${formatDateBR(c.on_date)}`} confirm={c.out_at ? "Excluir esta vinda do histórico? Não dá para desfazer." : "Excluir esta entrada? A criança sai da lista da sala, sem registrar quem buscou. Use só se ela entrou por engano."} />
                  </li>
                ))}
              </ul>
            ) : <p className="text-sm text-muted">Ainda não veio.</p>}
          </Card>
          <Card title="Apagar"><p className="mb-3 text-sm text-muted">Use quando a família pedir para tirar os dados do sistema.</p><DeleteKid id={kid.id} name={kid.full_name} /></Card>
        </div>
      </div>
    </>
  );
}
