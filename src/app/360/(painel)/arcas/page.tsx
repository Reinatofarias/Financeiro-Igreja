import { notFound } from "next/navigation";
import { countPeople, listLeaders, meetingLabel, myArks } from "../data";
import { GroupCards } from "../group-cards";
import { PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Arcas" };

export default async function ArcasPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  const [arks, leaders] = await Promise.all([myArks(me), listLeaders(me.org.id)]);
  if (!arks.length) notFound();
  const counts = await countPeople("ark_people", arks.map((a) => a.id));
  return (
    <>
      <PageHeader title="Arcas" description="A igreja nas casas durante a semana." />
      <GroupCards
        items={arks.map((a) => ({
          href: `/360/arcas/${a.slug}`,
          name: a.name,
          detail: a.for_leaders ? "Arca dos líderes" : meetingLabel(a),
          people: counts.get(a.id) ?? 0,
          leaders: leaders.filter((l) => l.ark_id === a.id).map((l) => l.full_name),
          color: a.color,
        }))}
      />
    </>
  );
}
