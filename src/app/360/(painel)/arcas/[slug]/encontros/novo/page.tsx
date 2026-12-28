import { notFound } from "next/navigation";
import { myArks } from "../../../../data";
import { listArkPeople } from "../../../data";
import { MeetingForm } from "../../../meeting-form";
import { PageHeader } from "@/components/ui";
import { lastMeetingDate } from "@/lib/arks";
import { requireChurch } from "@/lib/auth/church";
import { isIsoDate, todayIn } from "@/lib/dates";

export const metadata = { title: "Registrar encontro" };

export default async function NovoEncontroPage({ params, searchParams }: { params: Promise<{ slug: string }>; searchParams: Promise<{ dia?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { slug } = await params;
  const { dia } = await searchParams;
  const ark = (await myArks(me)).find((a) => a.slug === slug);
  if (!ark) notFound();
  const today = todayIn(me.org.timezone);
  const people = (await listArkPeople(ark.id)).filter((p) => p.is_active);
  return (
    <>
      <PageHeader title="Registrar encontro" description={`Arca ${ark.name}. Marque quem veio e salve.`} />
      <MeetingForm
        ark={{ id: ark.id, slug: ark.slug }}
        people={people.map((p) => ({ id: p.id, name: p.full_name, visitor: p.kind === "visitante", present: false }))}
        date={isIsoDate(dia) && dia <= today ? dia : lastMeetingDate(today, ark.weekday)}
        today={today}
      />
    </>
  );
}
