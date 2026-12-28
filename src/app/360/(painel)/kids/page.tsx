import { notFound } from "next/navigation";
import { listKids, servesKids, todayCheckins } from "./data";
import { KidsDesk } from "./forms";
import { ButtonLink, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { todayIn } from "@/lib/dates";

export const metadata = { title: "Kids" };

export default async function KidsPage({ searchParams }: { searchParams: Promise<{ busca?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await servesKids(me))) notFound();
  const today = todayIn(me.org.timezone);
  const [{ busca }, kids, checkins] = await Promise.all([searchParams, listKids(me.org.id), todayCheckins(me.org.id, today)]);
  return (
    <>
      <PageHeader
        title="Kids"
        description={checkins.length ? `Hoje ${checkins.length === 1 ? "veio 1 criança" : `vieram ${new Set(checkins.map((c) => c.kid_id)).size} crianças`}.` : "Entrada e saída das crianças, com código para o responsável."}
        actions={<ButtonLink href="/360/kids/nova">Cadastrar criança</ButtonLink>}
      />
      {kids ? <KidsDesk kids={kids} checkins={checkins} today={today} initial={typeof busca === "string" ? busca.slice(0, 120) : ""} timeZone={me.org.timezone} /> : <EmptyState title="Não foi possível carregar o Kids." />}
    </>
  );
}
