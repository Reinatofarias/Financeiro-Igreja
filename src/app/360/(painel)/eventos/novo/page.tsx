import { getChurchInfo } from "@/lib/church-server";
import { notFound } from "next/navigation";
import { mySectors } from "../../data";
import { EventForm } from "../forms";
import { Card, PageHeader } from "@/components/ui";
import { ChooseUnit } from "@/components/unit-picker";
import { requireChurch } from "@/lib/auth/church";
import { addDays, todayIn } from "@/lib/dates";

export const metadata = { title: "Novo evento" };

export default async function NovoEventoPage() {
  const me = await requireChurch();
  const church = await getChurchInfo();
  if (!me.ready) return null;
  if (!me.oversees) notFound();
  const sectors = await mySectors(me);
  const today = todayIn(me.org.timezone);
  const saturday = addDays(today, (6 - new Date(`${today}T00:00:00Z`).getUTCDay()) % 7);
  return (
    <>
      <PageHeader title="Novo evento" description="Ele fica guardado e só aparece no site quando você publicar." />
      {me.mustChooseUnit ? <ChooseUnit units={me.units} title="De qual unidade é o evento?" /> : <Card><EventForm location={[church.name, church.address].filter(Boolean).join(", ")} sectors={sectors.map(({ id, name }) => ({ id, name }))} date={saturday} timeZone={me.org.timezone} /></Card>}
    </>
  );
}
