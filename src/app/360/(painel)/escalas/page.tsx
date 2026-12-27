import Link from "next/link";
import { notFound } from "next/navigation";
import { mySectors } from "../data";
import { listRosters } from "./data";
import { MissingTables } from "./missing";
import { RosterList } from "./roster-list";
import { ButtonLink, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { todayIn } from "@/lib/dates";

export const metadata = { title: "Escalas" };

export default async function EscalasPage({ searchParams }: { searchParams: Promise<{ ver?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const sectors = await mySectors(me);
  if (!sectors.length) notFound();
  const past = (await searchParams).ver === "passadas";
  const rosters = await listRosters(sectors.map((s) => s.id), todayIn(me.org.timezone), past);
  if (!rosters) return <MissingTables />;
  const tab = "inline-flex min-h-10 items-center border-b-2 border-transparent px-1 text-sm font-medium text-muted aria-[current=page]:border-brand aria-[current=page]:text-brand";
  return (
    <>
      <PageHeader title="Escalas" description="Monte, envie pelo WhatsApp e acompanhe quem confirmou." actions={<ButtonLink href="/360/escalas/nova">Nova escala</ButtonLink>} />
      <nav aria-label="Período" className="flex gap-5 border-b border-line">
        <Link href="/360/escalas" aria-current={past ? undefined : "page"} className={tab}>Próximas</Link>
        <Link href="/360/escalas?ver=passadas" aria-current={past ? "page" : undefined} className={tab}>Passadas</Link>
      </nav>
      {rosters.length ? (
        <RosterList rosters={rosters} sectorName={(id) => (sectors.length > 1 ? sectors.find((s) => s.id === id)?.name : undefined)} />
      ) : (
        <EmptyState title={past ? "Nenhuma escala passada." : "Nenhuma escala marcada."}>{!past && "Crie a primeira e envie para a equipe."}</EmptyState>
      )}
    </>
  );
}
