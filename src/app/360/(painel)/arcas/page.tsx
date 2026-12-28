import { notFound } from "next/navigation";
import { countPeople, listLeaders, meetingLabel, myArks } from "../data";
import { GroupCards } from "../group-cards";
import { listMeetings, type MeetingSummary } from "./data";
import { PageHeader, Stat } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { addDays, formatDateBR, todayIn } from "@/lib/dates";

export const metadata = { title: "Arcas" };

export default async function ArcasPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  const [arks, leaders] = await Promise.all([myArks(me), listLeaders(me.org.id)]);
  if (!arks.length) notFound();
  const today = todayIn(me.org.timezone);
  const [counts, meetings] = await Promise.all([
    countPeople("ark_people", arks.map((a) => a.id)),
    listMeetings(me.org.id, addDays(today, -90)),
  ]);
  const week = (meetings ?? []).filter((m) => m.on_date > addDays(today, -7));
  const sum = (key: "present" | "visitors") => week.reduce((n, m) => n + m[key], 0);
  return (
    <>
      <PageHeader title="Arcas" description="A igreja nas casas durante a semana." />
      {meetings && arks.length > 1 && (
        <div className="grid grid-cols-3 gap-3">
          <Stat label="Arcas na semana" value={`${new Set(week.map((m) => m.ark_id)).size} de ${arks.length}`} />
          <Stat label="Presentes" value={sum("present")} />
          <Stat label="Visitantes" value={sum("visitors")} />
        </div>
      )}
      <GroupCards
        items={arks.map((a) => ({
          href: `/360/arcas/${a.slug}`,
          name: a.name,
          detail: a.for_leaders ? "Arca dos líderes" : meetingLabel(a),
          people: counts.get(a.id) ?? 0,
          leaders: leaders.filter((l) => l.ark_id === a.id).map((l) => l.full_name),
          color: a.color,
          note: meetings ? lastLabel(meetings.find((m) => m.ark_id === a.id)) : undefined,
        }))}
      />
    </>
  );
}

function lastLabel(m: MeetingSummary | undefined): string {
  return m ? `Último encontro em ${formatDateBR(m.on_date).slice(0, 5)}, com ${m.present === 1 ? "1 pessoa" : `${m.present} pessoas`}` : "Nenhum encontro nos últimos 90 dias";
}
