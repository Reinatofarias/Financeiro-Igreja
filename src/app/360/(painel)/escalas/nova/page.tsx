import { notFound } from "next/navigation";
import { z } from "zod";
import { mySectors } from "../../data";
import type { Roster } from "../data";
import { RosterForm } from "../forms";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { addDays, todayIn } from "@/lib/dates";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Nova escala" };

export default async function NovaEscalaPage({ searchParams }: { searchParams: Promise<{ setor?: string; copiar?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { setor, copiar } = await searchParams;
  const sectors = await mySectors(me);
  if (!sectors.length) notFound();
  const today = todayIn(me.org.timezone);
  let copy: Roster | undefined;
  if (z.uuid().safeParse(copiar).success) {
    const { data } = await (await createClient()).from("rosters").select("id, sector_id, title, on_date, starts_at, notes, songs").eq("id", copiar!).maybeSingle();
    if (!data) notFound();
    copy = data;
  }
  // A cópia sugere a semana seguinte; a nova, o próximo domingo.
  let date = copy ? addDays(copy.on_date, 7) : addDays(today, (7 - new Date(`${today}T00:00:00Z`).getUTCDay()) % 7);
  if (date < today) date = today;
  const options = copy ? sectors.filter((s) => s.id === copy.sector_id) : sectors;
  const chosen = options.length === 1 ? options[0] : options.find((s) => s.slug === setor);
  return (
    <>
      <PageHeader title={copy ? "Copiar escala" : "Nova escala"} description={copy ? "A equipe vem junto, menos quem avisou que não pode no dia." : options.length === 1 ? options[0].name : undefined} />
      <Card><RosterForm sectors={options.map(({ id, name }) => ({ id, name }))} sector={chosen?.id} copy={copy} date={date} songs={!chosen || chosen.base === "adorai"} /></Card>
    </>
  );
}
