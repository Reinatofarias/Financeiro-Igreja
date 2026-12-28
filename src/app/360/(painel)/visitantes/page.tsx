import { getChurchInfo } from "@/lib/church-server";
import Link from "next/link";
import { listJourneys, listOwners, managesVisitors, visitorSummary, type Journey } from "./data";
import { Reminders } from "@/components/reminders";
import { Badge, buttonStyles, ButtonLink, Card, cx, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { addDays, formatDateBR, todayIn } from "@/lib/dates";
import { whatsappUrl } from "@/lib/phone";
import { isOpen, OPEN_STEPS, STEP_LABEL, stepMessage, TRAIL } from "@/lib/visitors";

export const metadata = { title: "Visitantes" };

export default async function VisitantesPage({ searchParams }: { searchParams: Promise<{ passo?: string }> }) {
  const me = await requireChurch();
  const voice = await getChurchInfo();
  if (!me.ready) return null;
  const { passo } = await searchParams;
  const today = todayIn(me.org.timezone);
  const manager = await managesVisitors(me);
  const finished = manager && passo === "concluidos";
  const [open, closed, owners, summary] = await Promise.all([
    listJourneys(me.org.id),
    finished ? listJourneys(me.org.id, true) : null,
    listOwners(me.org.id),
    manager ? visitorSummary(me.org.id, addDays(today, -90)) : null,
  ]);
  const step = OPEN_STEPS.find((s) => s === passo);
  const shown = finished ? closed : step ? open?.filter((j) => j.step === step) : open;
  const owner = (j: Journey) => owners.find((o) => o.user_id === j.owner_id)?.full_name;
  const day = (iso: string) => formatDateBR(iso).slice(0, 5);
  const people = (n: number) => (n === 1 ? "1 pessoa" : `${n} pessoas`);
  return (
    <>
      <PageHeader
        title="Visitantes"
        description={manager ? "Quem chegou, em que passo está e quem cuida." : "Os visitantes que estão com você."}
        actions={<ButtonLink href="/360/visitantes/qr" variant="secondary">QR code do cadastro</ButtonLink>}
      />
      <Reminders quiet />
      {open && (
        <ul className="grid grid-cols-3 gap-2 sm:gap-3">
          {OPEN_STEPS.map((s) => {
            const here = open.filter((j) => j.step === s);
            const late = here.filter((j) => j.due_on && j.due_on < today).length;
            return (
              <li key={s}>
                <Link href={step === s ? "/360/visitantes" : `/360/visitantes?passo=${s}`} aria-current={step === s ? "true" : undefined}
                  className={cx("block h-full rounded-xl border bg-surface p-3 transition hover:border-brand/40 sm:p-4", step === s ? "border-brand ring-2 ring-brand/15" : "border-line")}>
                  <p className="text-xs font-medium text-muted sm:text-sm">{TRAIL[s].label}</p>
                  <p className="mt-1 text-2xl font-semibold">{here.length}</p>
                  <p className={cx("text-xs", late ? "font-medium text-expense" : "text-muted")}>{late ? `${late} ${late === 1 ? "atrasado" : "atrasados"}` : "em dia"}</p>
                </Link>
              </li>
            );
          })}
        </ul>
      )}
      {summary && summary.entered > 0 && (
        <p className="text-sm text-muted">
          Nos últimos 90 dias {summary.entered === 1 ? "chegou" : "chegaram"} {people(summary.entered)}.
          {summary.joined > 0 && ` ${summary.joined} já ${summary.joined === 1 ? "faz" : "fazem"} parte da igreja.`}
          {summary.ended > 0 && ` ${summary.ended} não ${summary.ended === 1 ? "quis" : "quiseram"} seguir.`}{" "}
          <Link href={finished ? "/360/visitantes" : "/360/visitantes?passo=concluidos"} className="font-medium text-brand underline">{finished ? "Ver em andamento" : "Ver concluídos"}</Link>
        </p>
      )}
      {!shown?.length ? (
        <EmptyState title={!shown ? "Não foi possível carregar os visitantes." : finished ? "Nenhuma jornada concluída ainda." : step ? "Ninguém neste passo." : "Nenhum visitante em andamento."}>
          {shown && !finished && !step && "Quem se cadastrar pelo QR code ou visitar uma arca aparece aqui."}
        </EmptyState>
      ) : (
        <Card>
          <ul className="-my-3 divide-y divide-line">
            {shown.map((j) => (
              <li key={j.id} className="flex flex-wrap items-center gap-x-3 gap-y-2 py-3">
                <div className="min-w-0 flex-1 basis-56">
                  <Link href={`/360/visitantes/${j.id}`} className="font-medium hover:text-brand hover:underline">{j.person?.full_name ?? "Visitante"}</Link>
                  <p className="text-sm text-muted">{isOpen(j.step) ? TRAIL[j.step].todo : `${STEP_LABEL[j.step]}, em ${day(todayIn(me.org.timezone, new Date(j.closed_at!)))}`}</p>
                  {isOpen(j.step) && (
                    <p className="mt-1 flex flex-wrap items-center gap-2 text-xs text-muted">
                      {j.due_on && (j.due_on < today ? <Badge tone="bad">Atrasado desde {day(j.due_on)}</Badge> : <Badge>{j.due_on === today ? "Hoje" : `Até ${day(j.due_on)}`}</Badge>)}
                      {!j.owner_id ? <Badge tone="warn">Sem responsável</Badge> : j.owner_id === me.userId ? "Com você" : `Com ${owner(j) ?? "alguém que perdeu o acesso"}`}
                    </p>
                  )}
                </div>
                {isOpen(j.step) && j.person?.phone && (
                  <a href={whatsappUrl(j.person.phone, stepMessage(voice, j.step, j.person.full_name, me.name))} target="_blank" rel="noreferrer" className={buttonStyles.secondary} aria-label={`Mandar mensagem para ${j.person.full_name}`}>Mandar mensagem</a>
                )}
              </li>
            ))}
          </ul>
        </Card>
      )}
    </>
  );
}
