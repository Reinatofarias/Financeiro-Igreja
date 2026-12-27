import { notFound } from "next/navigation";
import { listLeaders, meetingLabel, myArks, WEEKDAYS } from "../../data";
import { AddPerson, ArkForm } from "../../forms";
import { PeopleList, type ListedPerson } from "../../people-list";
import { Card, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Arca" };

export default async function ArcaPage({ params }: { params: Promise<{ slug: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { slug } = await params;
  const ark = (await myArks(me)).find((a) => a.slug === slug);
  if (!ark) notFound();
  const supabase = await createClient();
  const [{ data }, leaders] = await Promise.all([
    supabase.from("ark_people").select("person:people(id, full_name, phone, kind, is_active)").eq("ark_id", ark.id),
    listLeaders(me.org.id),
  ]);
  const people = ((data ?? []) as unknown as { person: ListedPerson | null }[]).flatMap((r) => r.person ?? []).sort((a, b) => a.full_name.localeCompare(b.full_name, "pt-BR"));
  const names = leaders.filter((l) => l.ark_id === ark.id).map((l) => l.full_name).join(", ");
  return (
    <>
      <PageHeader title={ark.name} description={`${meetingLabel(ark)}. ${names ? `Liderança: ${names}` : "Ainda sem líder."}`} />
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
        <div className="space-y-5">
          {people.length ? <PeopleList people={people} group={{ ark: ark.id }} /> : <EmptyState title="Ninguém nesta arca ainda." />}
          <Card title="Encontro da arca"><ArkForm ark={ark} weekdays={WEEKDAYS} /></Card>
        </div>
        <Card title="Adicionar pessoa"><AddPerson ark={ark.id} newHref={`/360/pessoas/nova?arca=${ark.slug}`} /></Card>
      </div>
    </>
  );
}
