import { notFound } from "next/navigation";
import { listLeaders, mySectors } from "../../data";
import { AddPerson } from "../../forms";
import { PeopleList, type ListedPerson } from "../../people-list";
import { Card, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Setor" };

export default async function SetorPage({ params }: { params: Promise<{ slug: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { slug } = await params;
  const sector = (await mySectors(me)).find((s) => s.slug === slug);
  if (!sector) notFound();
  const supabase = await createClient();
  const [{ data }, leaders] = await Promise.all([
    supabase.from("sector_people").select("person:people(id, full_name, phone, kind, is_active)").eq("sector_id", sector.id),
    listLeaders(me.org.id),
  ]);
  const people = ((data ?? []) as unknown as { person: ListedPerson | null }[]).flatMap((r) => r.person ?? []).sort((a, b) => a.full_name.localeCompare(b.full_name, "pt-BR"));
  const names = leaders.filter((l) => l.sector_id === sector.id).map((l) => l.full_name).join(", ");
  return (
    <>
      <PageHeader title={sector.name} description={names ? `Liderança: ${names}` : "Ainda sem líder."} />
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
        {people.length ? <PeopleList people={people} group={{ sector: sector.id }} /> : <EmptyState title="Ninguém neste setor ainda." />}
        <Card title="Adicionar pessoa"><AddPerson sector={sector.id} newHref={`/360/pessoas/nova?setor=${sector.slug}`} /></Card>
      </div>
    </>
  );
}
