import Link from "next/link";
import { notFound } from "next/navigation";
import { PrintButton } from "@/components/print-button";
import { buttonStyles, ButtonLink, Card, Notice, PageHeader, Stat } from "@/components/ui";
import { missedMessage } from "@/lib/arks";
import { requireChurch } from "@/lib/auth/church";
import { average, highlights, versus, type CareReport } from "@/lib/care-report";
import { getChurchInfo } from "@/lib/church-server";
import { addMonths, isIsoDate, monthLabel, monthStart, todayIn } from "@/lib/dates";
import { whatsappUrl } from "@/lib/phone";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Relatório do mês" };

export default async function RelatorioPage({ searchParams }: { searchParams: Promise<{ mes?: string }> }) {
  const me = await requireChurch();
  if (!me.ready || !me.oversees) notFound();
  const { mes } = await searchParams;
  const current = monthStart(todayIn(me.org.timezone));
  const asked = `${mes}-01`;
  const month = isIsoDate(asked) && asked <= current && asked >= "2000-01-01" ? asked : current;
  const [voice, { data, error }] = await Promise.all([getChurchInfo(), (await createClient()).rpc("pastor_report", { p_org: me.org.id, p_month: month })]);
  const r = data as CareReport | null;
  const last = monthLabel(addMonths(month, -1), true).split(" ")[0];
  const link = (n: number) => `/360/relatorio?mes=${addMonths(month, n).slice(0, 7)}`;
  return (
    <>
      <PageHeader
        title="Relatório do mês"
        description={<span className="first-letter:uppercase">{monthLabel(month, true)}{month === current && ", até hoje"}. {me.unit ? `${voice.name}, ${me.units.find((u) => u.id === me.unit)?.name}` : me.wholeChurch ? voice.name : `${voice.name}, ${me.units.map((u) => u.name).join(", ")}`}.</span>}
        actions={<><ButtonLink href={link(-1)} variant="secondary">Mês anterior</ButtonLink>{month < current && <ButtonLink href={link(1)} variant="secondary">Mês seguinte</ButtonLink>}<PrintButton /></>}
      />
      {error || !r ? <Notice tone="bad">Não foi possível montar o relatório agora. Tente de novo em instantes.</Notice> : <Report r={r} last={last} voice={voice} />}
    </>
  );
}

function Report({ r, last, voice }: { r: CareReport; last: string; voice: Awaited<ReturnType<typeof getChurchInfo>> }) {
  const { now, before } = r;
  const alerts = highlights(r);
  const mean = average(now.presence, now.meetings);
  const facts: [string, string][] = [
    ["Pedidos de oração", `${now.prayers} novos, ${now.answered} respondidos`],
    ["Atendimentos nos setores", `${now.referrals} encaminhados, ${now.attended} concluídos`],
    ["Escalas", `${now.served} ${now.served === 1 ? "pessoa confirmou" : "pessoas confirmaram"}, ${now.refused} ${now.refused === 1 ? "recusa" : "recusas"}`],
    ["Eventos", now.events ? `${now.events}, com ${now.registered} inscritos e ${now.arrived} presentes` : "Nenhum no mês"],
    ["Kids", now.kid_days ? `${now.kids} ${now.kids === 1 ? "criança" : "crianças"} em ${now.kid_days} ${now.kid_days === 1 ? "dia" : "dias"}` : "Nenhuma entrada no mês"],
  ];
  return (
    <>
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <Stat label="Visitantes" value={now.visitors} help={versus(now.visitors, before.visitors, last)} featured />
        <Stat label="Integrados" value={now.joined} help={versus(now.joined, before.joined, last)} />
        <Stat label="Encontros das arcas" value={now.meetings} help={versus(now.meetings, before.meetings, last)} />
        <Stat label="Média por encontro" value={mean} help={versus(mean, average(before.presence, before.meetings), last)} />
      </div>
      <Card title="Para conversar com a liderança">
        {alerts.length ? <ul className="list-disc space-y-1.5 pl-5 text-sm">{alerts.map((a) => <li key={a}>{a}</li>)}</ul> : <p className="text-sm text-muted">Nada pendente neste mês.</p>}
      </Card>
      <div className="grid items-start gap-5 lg:grid-cols-2">
        <Card title="Arcas">
          {r.arks.length ? (
            <ul className="-my-2 divide-y divide-line">
              {r.arks.map((a) => (
                <li key={a.slug} className="flex items-center gap-3 py-2.5 text-sm">
                  <span aria-hidden className="h-2.5 w-2.5 shrink-0 rounded-full" style={{ background: a.color }} />
                  <Link href={`/360/arcas/${a.slug}`} className="min-w-0 flex-1 truncate font-medium hover:text-brand hover:underline">{a.name}</Link>
                  <span className="text-right text-xs text-muted">
                    {a.meetings ? <>{a.meetings} {a.meetings === 1 ? "encontro" : "encontros"}, média de {average(a.presence, a.meetings)}{a.visitors > 0 && <><br />{a.visitors} {a.visitors === 1 ? "visitante" : "visitantes"}</>}</> : "Sem encontro registrado"}
                  </span>
                </li>
              ))}
            </ul>
          ) : <p className="text-sm text-muted">Nenhuma arca ativa.</p>}
        </Card>
        <Card title="Outros cuidados">
          <dl className="-my-2 divide-y divide-line text-sm">
            {facts.map(([k, v]) => <div key={k} className="flex flex-wrap justify-between gap-x-4 py-2.5"><dt className="font-medium">{k}</dt><dd className="text-muted">{v}</dd></div>)}
          </dl>
        </Card>
      </div>
      {r.absent.length > 0 && (
        <Card title="Não foram a nenhum encontro da arca">
          <ul className="-my-2 divide-y divide-line">
            {r.absent.map((p) => (
              <li key={`${p.id}${p.ark}`} className="flex items-center gap-3 py-2.5">
                <div className="min-w-0 flex-1">
                  <Link href={`/360/pessoas/${p.id}`} className="-my-2 block truncate py-2 font-medium hover:text-brand hover:underline">{p.name}</Link>
                  <p className="text-xs text-muted">{p.ark}, {p.times} encontros</p>
                </div>
                {p.phone && <a href={whatsappUrl(p.phone, missedMessage(voice, p.name, p.ark))} target="_blank" rel="noreferrer" aria-label={`Mandar mensagem para ${p.name}`} className={`${buttonStyles.secondary} no-print`}>Mandar mensagem</a>}
              </li>
            ))}
          </ul>
        </Card>
      )}
      {r.waiting.length > 0 && (
        <Card title="Esperando atendimento hoje">
          <ul className="flex flex-wrap gap-2">{r.waiting.map((w) => <li key={w.slug}><Link href={`/360/setores/${w.slug}`} className="block rounded-full border border-line px-3 py-1.5 text-sm font-medium hover:border-brand/40">{w.name}: {w.total}</Link></li>)}</ul>
        </Card>
      )}
    </>
  );
}
