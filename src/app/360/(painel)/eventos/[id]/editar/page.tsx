import { notFound } from "next/navigation";
import { z } from "zod";
import { mySectors } from "../../../data";
import { getEvent } from "../../data";
import { EventForm } from "../../forms";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Editar evento" };

export default async function EditarEventoPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { id } = await params;
  if (!me.oversees || !z.uuid().safeParse(id).success) notFound();
  const [event, sectors] = await Promise.all([getEvent(id), mySectors(me)]);
  if (!event) notFound();
  return (
    <>
      <PageHeader title="Editar evento" description={event.title} />
      <Card><EventForm event={event} sectors={sectors.map(({ id, name }) => ({ id, name }))} date="" timeZone={me.org.timezone} /></Card>
    </>
  );
}
