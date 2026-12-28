import { getChurchInfo } from "@/lib/church-server";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { listArks, myArks } from "../../data";
import { getJourney, listEvents, listOwners, managesVisitors } from "../data";
import { ArkForm, OwnerForm, StepForm } from "../forms";
import { DeleteItem } from "@/components/delete-item";
import { buttonStyles, Card, cx, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { formatDateBR, formatDateTimeBR, todayIn } from "@/lib/dates";
import { formatPhone, whatsappUrl } from "@/lib/phone";
import { HOW_LABEL, isOpen, OPEN_STEPS, SOURCE_LABEL, STEP_LABEL, stepMessage, TRAIL } from "@/lib/visitors";

export const metadata = { title: "Visitante" };

export default async function VisitantePage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  const voice = await getChurchInfo();
  if (!me.ready) return null;
  const { id } = await params;
  if (!z.uuid().safeParse(id).success) notFound();
  const j = await getJourney(id);
  if (!j?.person) notFound();
  const [events, owners, manager, arks, mine] = await Promise.all([listEvents(id), listOwners(me.org.id), managesVisitors(me), listArks(me.org.id), myArks(me)]);
  const today = todayIn(me.org.timezone);
  const { step } = j;
  const open = isOpen(step);
  const ark = arks.find((a) => a.id === j.ark_id);
  const by = (user: string | null) => owners.find((o) => o.user_id === user)?.full_name;
  const facts = [
    ["Chegou em", formatDateBR(todayIn(me.org.timezone, new Date(j.created_at)))],
    ["Como entrou", SOURCE_LABEL[j.source]],
    ["WhatsApp", formatPhone(j.person.phone)],
    ["Bairro", j.neighborhood],
    ["Conheceu a igreja por", j.how_found && HOW_LABEL[j.how_found]],
    ["Arca", ark ? ark.name : j.wants_ark ? "Quer conhecer uma" : null],
    ["Quem cuida", j.owner_id ? by(j.owner_id) ?? "Alguém que perdeu o acesso" : "Ninguém ainda"],
  ].filter((f) => f[1]);
  return (
    <>
      <PageHeader
        title={j.person.full_name}
        description={open ? `${TRAIL[step].todo}${j.due_on ? `, ${j.due_on < today ? "atrasado desde" : "até"} ${formatDateBR(j.due_on).slice(0, 5)}` : ""}.` : `${STEP_LABEL[step]}.`}
        actions={j.person.phone && <a href={whatsappUrl(j.person.phone, open ? stepMessage(voice, step, j.person.full_name, me.name) : undefined)} target="_blank" rel="noreferrer" className={buttonStyles.primary}>Mandar mensagem</a>}
      />
      {open && (
        <ol className="grid grid-cols-3 gap-2" aria-label="Passos da jornada">
          {OPEN_STEPS.map((s, i) => {
            const at = OPEN_STEPS.indexOf(step);
            return (
              <li key={s} aria-current={i === at ? "step" : undefined} className={cx("border-t-4 pt-2 text-sm", i < at ? "border-brand text-muted" : i === at ? "border-gold font-semibold" : "border-line text-muted")}>
                {TRAIL[s].label}{i < at && <span className="sr-only"> (feito)</span>}
              </li>
            );
          })}
        </ol>
      )}
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
        <div className="space-y-5">
          <Card title={open ? TRAIL[step].todo : STEP_LABEL[step]}><StepForm key={step} id={j.id} step={step} /></Card>
          {j.prayer && <Card title="Pedido de oração"><p className="whitespace-pre-line text-sm wrap-anywhere">{j.prayer}</p></Card>}
          <Card title="Histórico">
            <ul className="-my-2 divide-y divide-line">
              {events.map((e) => (
                <li key={e.id} className="py-2 text-sm">
                  <p><span className="font-medium">{STEP_LABEL[e.step]}</span> <span className="text-muted">{formatDateTimeBR(e.created_at, me.org.timezone)}{by(e.created_by) && `, por ${by(e.created_by)}`}</span></p>
                  {e.note && <p className="mt-0.5 whitespace-pre-line wrap-anywhere">{e.note}</p>}
                </li>
              ))}
            </ul>
          </Card>
        </div>
        <div className="space-y-5">
          <Card>
            <dl className="space-y-3 text-sm">
              {facts.map(([k, v]) => <div key={k}><dt className="text-xs text-muted">{k}</dt><dd className="font-medium">{v}</dd></div>)}
            </dl>
            <p className="mt-4 text-sm"><Link href={`/360/pessoas/${j.person_id}`} className="font-medium text-brand underline">Abrir o cadastro</Link></p>
          </Card>
          {open && manager && <Card><OwnerForm id={j.id} owner={j.owner_id} owners={owners} /></Card>}
          {open && !j.ark_id && mine.length > 0 && <Card><ArkForm person={j.person_id} arks={mine.map(({ id, name }) => ({ id, name }))} /></Card>}
          {manager && (
            <Card title="Excluir">
              <p className="mb-3 text-sm text-muted">Apaga este acompanhamento e o histórico dele. O cadastro da pessoa continua em Pessoas.</p>
              <DeleteItem type="visitante" id={j.id} name="acompanhamento" to="/360/visitantes" label="Excluir acompanhamento" confirm={`Excluir o acompanhamento de ${j.person.full_name}? Não dá para desfazer.`} />
            </Card>
          )}
        </div>
      </div>
    </>
  );
}
