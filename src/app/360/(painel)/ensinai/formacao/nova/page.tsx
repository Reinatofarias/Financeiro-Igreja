import { notFound } from "next/navigation";
import { teaches } from "../../data";
import { ProgramForm } from "../../forms";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Nova formação" };

export default async function NovaFormacaoPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await teaches(me))) notFound();
  return (
    <>
      <PageHeader title="Nova formação" description="Junta várias disciplinas. O aluno se inscreve uma vez e entra em todas." />
      <Card><ProgramForm /></Card>
    </>
  );
}
