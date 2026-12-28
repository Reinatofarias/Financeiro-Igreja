import { notFound } from "next/navigation";
import { teaches } from "../data";
import { CourseForm } from "../forms";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Novo curso" };

export default async function NovoCursoPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await teaches(me))) notFound();
  return (
    <>
      <PageHeader title="Novo curso" description="Depois de criar, você coloca as aulas e publica no site." />
      <Card><CourseForm /></Card>
    </>
  );
}
