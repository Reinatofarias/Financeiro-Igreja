import Link from "next/link";
import { eventTotals, listEvents } from "./data";
import { Badge, ButtonLink, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { localParts, whenLabel } from "@/lib/events";

export const metadata = { title: "Eventos" };

export default async function EventosPage({ searchParams }: { searchParams: Promise<{ ver?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const past = (await searchParams).ver === "passados";
  const [events, totals] = await Promise.all([listEvents(me.org.id, past), eventTotals(me.org.id)]);
  const tab = "inline-flex min-h-10 items-center border-b-2 border-transparent px-1 text-sm font-medium text-muted aria-[current=page]:border-brand aria-[current=page]:text-brand";
  return (
    <>
      <PageHeader
        title="Eventos"
        description={me.oversees ? "Crie o evento, publique no site e acompanhe as inscrições." : "Os eventos em que o seu setor recebe na porta."}
        actions={me.oversees && <ButtonLink href="/360/eventos/novo">Novo evento</ButtonLink>}
      />
      <nav aria-label="Período" className="flex gap-5 border-b border-line">
        <Link href="/360/eventos" aria-current={past ? undefined : "page"} className={tab}>Próximos</Link>
        <Link href="/360/eventos?ver=passados" aria-current={past ? "page" : undefined} className={tab}>Passados</Link>
      </nav>
      {!events?.length ? (
        <EmptyState title={!events ? "Não foi possível carregar os eventos." : past ? "Nenhum evento passado." : "Nenhum evento marcado."}>
          {events && !past && (me.oversees ? "Crie o primeiro. Ele só aparece no site quando você publicar." : "Quando o seu setor for escolhido para um evento, ele aparece aqui.")}
        </EmptyState>
      ) : (
        <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
          {events.map((e) => {
            const t = totals.get(e.id);
            const { date } = localParts(e.starts_at, me.org.timezone);
            return (
              <li key={e.id}>
                <Link href={`/360/eventos/${e.id}`} className="flex items-center gap-4 px-4 py-3.5 transition hover:bg-bg">
                  <span aria-hidden className="w-11 shrink-0 text-center leading-none">
                    <span className="num block text-xl font-semibold">{date.slice(8)}</span>
                    <span className="mt-1 block text-xs text-muted">{new Intl.DateTimeFormat("pt-BR", { month: "short", timeZone: "UTC" }).format(new Date(`${date}T00:00:00Z`)).replace(".", "")}</span>
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block truncate font-medium">{e.title}</span>
                    <span className="block truncate text-xs text-muted">{whenLabel(e.starts_at, e.ends_at, me.org.timezone)}</span>
                  </span>
                  {e.status === "rascunho" ? <Badge tone="warn">Fora do site</Badge> : e.status === "cancelado" ? <Badge tone="bad">Cancelado</Badge>
                    : e.registration ? <Badge tone="good">{past ? `${t?.arrived ?? 0} vieram` : `${t?.people ?? 0}${e.capacity ? ` de ${e.capacity}` : ""} inscritos`}</Badge> : <Badge>Aberto a todos</Badge>}
                </Link>
              </li>
            );
          })}
        </ul>
      )}
    </>
  );
}
