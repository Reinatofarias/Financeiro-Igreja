import { getChurchInfo } from "@/lib/church-server";
import Link from "next/link";
import { notFound } from "next/navigation";
import { leadership, listLeaders, meetingLabel, myArks, WEEKDAYS } from "../../data";
import { AddPerson, ArkForm } from "../../forms";
import { PeopleList } from "../../people-list";
import { listArkPeople, listMeetings, listPrayers, type MeetingSummary } from "../data";
import { Prayers } from "../prayers";
import { Reminders } from "@/components/reminders";
import { buttonStyles, ButtonLink, Card, EmptyState, Notice, PageHeader } from "@/components/ui";
import { absenceStreaks, inviteDay, inviteMessage, missedMessage, visitorMessage, type AttendanceRow } from "@/lib/arks";
import { requireChurch } from "@/lib/auth/church";
import { addDays, longDate, todayIn } from "@/lib/dates";
import { whatsappUrl } from "@/lib/phone";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Arca" };

export default async function ArcaPage({ params }: { params: Promise<{ slug: string }> }) {
  const me = await requireChurch();
  const voice = await getChurchInfo();
  if (!me.ready) return null;
  const { slug } = await params;
  const ark = (await myArks(me)).find((a) => a.slug === slug);
  if (!ark) notFound();
  const today = todayIn(me.org.timezone);
  const [people, leaders, meetings, prayers] = await Promise.all([
    listArkPeople(ark.id),
    listLeaders(me.org.id),
    listMeetings(me.org.id, addDays(today, -180), ark.id),
    listPrayers(ark.id),
  ]);
  const recent = (meetings ?? []).slice(0, 8);
  const { data: rows } = recent.length
    ? await (await createClient()).from("ark_attendance").select("meeting_id, person_id, present").in("meeting_id", recent.map((m) => m.id))
    : { data: [] };
  const attendance = (rows ?? []) as AttendanceRow[];
  const streaks = absenceStreaks(recent.map((m) => m.id), attendance);
  const cameLast = new Set(attendance.filter((r) => r.present && r.meeting_id === recent[0]?.id).map((r) => r.person_id));
  const when = ark.weekday === null ? "" : meetingLabel(ark).toLowerCase();
  // No dia da arca, os visitantes recebem o convite; nos outros dias, o agradecimento de quem veio.
  const inviting = inviteDay(today, ark.weekday, ark.starts_at);
  const inviteWhen = `${inviting === "hoje" ? "Hoje" : "Amanhã"}${ark.starts_at ? `, às ${ark.starts_at.slice(0, 5)},` : ""}`;
  const care = people.filter((p) => p.is_active).flatMap((p) => {
    const missed = streaks.get(p.id) ?? 0;
    if (inviting && p.kind === "visitante") return [{ ...p, why: `Visitante: chame para o encontro de ${inviting}`, text: inviteMessage(voice, p.full_name, ark.name, inviteWhen, ark.address) }];
    if (p.kind === "visitante" && cameLast.has(p.id)) return [{ ...p, why: "Visitou no último encontro", text: visitorMessage(voice, p.full_name, ark.name, when) }];
    if (missed >= 2) return [{ ...p, why: `Faltou aos últimos ${missed} encontros`, text: missedMessage(voice, p.full_name, ark.name) }];
    return [];
  });
  const lead = leadership(leaders, ark.id);
  return (
    <>
      <PageHeader
        title={ark.name}
        description={`${meetingLabel(ark)}. ${lead.text}`}
        actions={<>
          {me.isAdmin && <ButtonLink href={`/360/usuarios?arca=${ark.slug}${lead.leader ? "&auxiliar=1" : ""}`} variant="secondary">{lead.leader ? "Adicionar auxiliar" : "Definir líder"}</ButtonLink>}
          <ButtonLink href={`/360/arcas/${ark.slug}/encontros/novo`}>Registrar encontro</ButtonLink>
        </>}
      />
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
        <div className="space-y-5">
          {me.grants.some((g) => g.ark_id === ark.id) && <Reminders quiet />}
          {care.length > 0 && (
            <Card title={inviting ? `Antes do encontro de ${inviting}` : "Para cuidar nesta semana"}>
              <ul className="-my-2 divide-y divide-line">
                {care.map((p) => (
                  <li key={p.id} className="flex items-center gap-3 py-2.5">
                    <div className="min-w-0 flex-1">
                      <Link href={`/360/pessoas/${p.id}`} className="-my-2 block truncate py-2 font-medium hover:text-brand hover:underline">{p.full_name}</Link>
                      <p className="text-xs text-muted">{p.why}{!p.phone && ", sem WhatsApp no cadastro"}</p>
                    </div>
                    {p.phone && <a href={whatsappUrl(p.phone, p.text)} target="_blank" rel="noreferrer" aria-label={`Mandar mensagem para ${p.full_name}`} className={buttonStyles.secondary}>Mandar mensagem</a>}
                  </li>
                ))}
              </ul>
            </Card>
          )}
          {prayers === null ? (
            <Notice>Não foi possível carregar os pedidos de oração agora. Tente de novo em instantes.</Notice>
          ) : (
            <Prayers ark={ark.id} people={people.filter((p) => p.is_active).map((p) => ({ id: p.id, name: p.full_name }))} prayers={prayers} timezone={me.org.timezone} />
          )}
          <section className="space-y-3">
            <h2 className="text-[15px] font-semibold tracking-tight">Encontros</h2>
            {meetings === null ? (
              <Notice>Não foi possível carregar os encontros agora. Tente de novo em instantes.</Notice>
            ) : recent.length ? (
              <MeetingList meetings={recent} slug={ark.slug} />
            ) : (
              <EmptyState title="Nenhum encontro registrado ainda.">Depois do encontro, toque em Registrar encontro e marque quem veio.</EmptyState>
            )}
          </section>
          <section className="space-y-3">
            <h2 className="text-[15px] font-semibold tracking-tight">Pessoas</h2>
            {people.length ? <PeopleList people={people} group={{ ark: ark.id }} /> : <EmptyState title="Ninguém nesta arca ainda." />}
          </section>
        </div>
        <div className="space-y-5">
          <div id="adicionar" className="scroll-mt-20"><Card title="Adicionar pessoa"><AddPerson ark={ark.id} newHref={`/360/pessoas/nova?arca=${ark.slug}`} /></Card></div>
          <div id="encontro" className="scroll-mt-20"><Card title="Dia e local do encontro"><ArkForm ark={ark} weekdays={WEEKDAYS} /></Card></div>
        </div>
      </div>
    </>
  );
}

function MeetingList({ meetings, slug }: { meetings: MeetingSummary[]; slug: string }) {
  return (
    <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
      {meetings.map((m) => (
        <li key={m.id}>
          <Link href={`/360/arcas/${slug}/encontros/${m.id}`} className="flex items-center gap-4 px-4 py-3 transition hover:bg-bg">
            <span className="min-w-0 flex-1">
              <span className="block font-medium first-letter:uppercase">{longDate(m.on_date)}</span>
              {m.topic && <span className="block truncate text-xs text-muted">{m.topic}</span>}
            </span>
            <span className="shrink-0 text-right">
              <span className="num block font-semibold">{m.present === 1 ? "1 pessoa" : `${m.present} pessoas`}</span>
              {m.visitors > 0 && <span className="block text-xs text-muted">{m.visitors === 1 ? "1 visitante" : `${m.visitors} visitantes`}</span>}
            </span>
          </Link>
        </li>
      ))}
    </ul>
  );
}
