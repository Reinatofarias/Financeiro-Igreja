import { notFound } from "next/navigation";
import { listPrograms, teaches } from "../data";
import { CourseForm } from "../forms";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Novo curso" };

export default async function NovoCursoPage({ searchParams }: { searchParams: Promise<{ formacao?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await teaches(me))) notFound();
  const [programs, { formacao }] = await Promise.all([listPrograms(me.org.id), searchParams]);
  const program = programs.find((p) => p.id === formacao);
  return (
    <>
      <PageHeader title={program ? "Nova disciplina" : "Novo curso"} description={program ? `Na formação ${program.title}. Depois de criar, você coloca as aulas.` : "Depois de criar, você coloca as aulas e publica no site."} />
      <Card><CourseForm programs={programs} program={program?.id} /></Card>
    </>
  );
}
