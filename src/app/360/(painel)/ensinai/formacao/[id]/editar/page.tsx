import { notFound } from "next/navigation";
import { z } from "zod";
import { getProgram } from "../../../data";
import { ProgramForm } from "../../../forms";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Editar formação" };

export default async function EditarFormacaoPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { id } = await params;
  const program = z.uuid().safeParse(id).success ? await getProgram(id) : null; // o RLS só devolve para quem cuida do Ensinai
  if (!program) notFound();
  return (
    <>
      <PageHeader title="Editar formação" description={program.title} />
      <Card><ProgramForm program={program} /></Card>
    </>
  );
}
