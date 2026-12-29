import { notFound } from "next/navigation";
import { listKids, screenLink, servesKids, todayCheckins } from "./data";
import { KidsDesk } from "./forms";
import { ButtonLink, buttonStyles, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { todayIn } from "@/lib/dates";

export const metadata = { title: "Kids" };

export default async function KidsPage({ searchParams }: { searchParams: Promise<{ busca?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await servesKids(me))) notFound();
  const today = todayIn(me.org.timezone);
  const [{ busca }, kids, checkins, screen] = await Promise.all([searchParams, listKids(me.org.id), todayCheckins(me.org.id, today), screenLink(me.org.id)]);
  const came = new Set(checkins.map((c) => c.kid_id)).size;
  return (
    <>
      <PageHeader
        title="Kids"
        description={came ? `Hoje ${came === 1 ? "veio 1 criança" : `vieram ${came} crianças`}.` : "Entrada e saída das crianças, com código para o responsável."}
        actions={<><ButtonLink href="/360/kids/nova">Cadastrar criança</ButtonLink>{screen && !me.mustChooseUnit && <a href={`/360/telao/${screen}`} target="_blank" rel="noreferrer" className={buttonStyles.secondary}>Abrir telão</a>}</>}
      />
      {kids ? <KidsDesk kids={kids} checkins={checkins} today={today} initial={typeof busca === "string" ? busca.slice(0, 120) : ""} timeZone={me.org.timezone} /> : <EmptyState title="Não foi possível carregar o Kids." />}
    </>
  );
}
