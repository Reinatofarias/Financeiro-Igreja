import { notFound } from "next/navigation";
import { z } from "zod";
import { myArks } from "../../../../data";
import { listArkPeople } from "../../../data";
import { DeleteMeetingForm, MeetingForm } from "../../../meeting-form";
import { PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { longDate, todayIn } from "@/lib/dates";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Encontro" };

export default async function EncontroPage({ params }: { params: Promise<{ slug: string; id: string }> }) {
  const me = await requireChurch();
  const { slug, id } = await params;
  if (!me.ready || !z.uuid().safeParse(id).success) notFound();
  const ark = (await myArks(me)).find((a) => a.slug === slug);
  if (!ark) notFound();
  const supabase = await createClient();
  const [{ data: meeting }, { data: rows, error }, current] = await Promise.all([
    supabase.from("ark_meetings").select("id, on_date, topic, notes, extra_visitors").eq("id", id).eq("ark_id", ark.id).maybeSingle(),
    supabase.from("ark_attendance").select("person_id, present, visitor, person:people(full_name)").eq("meeting_id", id),
    listArkPeople(ark.id),
  ]);
  if (!meeting) notFound();
  // Sem a lista do dia, salvar viraria falta para todo mundo.
  if (error) throw new Error("presença indisponível");
  const listed = (rows as unknown as { person_id: string; present: boolean; visitor: boolean; person: { full_name: string } | null }[]).map((r) => ({
    id: r.person_id, name: r.person?.full_name ?? "Pessoa que saiu da arca", visitor: r.visitor, present: r.present,
  }));
  const joined = current
    .filter((p) => p.is_active && !listed.some((l) => l.id === p.id))
    .map((p) => ({ id: p.id, name: p.full_name, visitor: p.kind === "visitante", present: false }));
  return (
    <>
      <PageHeader title="Encontro" description={`Arca ${ark.name} · ${longDate(meeting.on_date)}`} />
      <MeetingForm
        ark={{ id: ark.id, slug: ark.slug }}
        people={[...listed, ...joined].sort((a, b) => a.name.localeCompare(b.name, "pt-BR"))}
        meeting={meeting}
        date={meeting.on_date}
        today={todayIn(me.org.timezone)}
      />
      <DeleteMeetingForm id={meeting.id} slug={ark.slug} />
    </>
  );
}
