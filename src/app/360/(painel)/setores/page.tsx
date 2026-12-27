import { notFound } from "next/navigation";
import { countPeople, listLeaders, mySectors } from "../data";
import { GroupCards } from "../group-cards";
import { PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Setores" };

export default async function SetoresPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  const [sectors, leaders] = await Promise.all([mySectors(me), listLeaders(me.org.id)]);
  if (!sectors.length) notFound();
  const counts = await countPeople("sector_people", sectors.map((s) => s.id));
  return (
    <>
      <PageHeader title="Setores" description="Quem serve em cada área da igreja." />
      <GroupCards
        items={sectors.map((s) => ({
          href: `/360/setores/${s.slug}`,
          name: s.name,
          detail: s.description ?? "",
          people: counts.get(s.id) ?? 0,
          leaders: leaders.filter((l) => l.sector_id === s.id).map((l) => l.full_name),
        }))}
      />
    </>
  );
}
