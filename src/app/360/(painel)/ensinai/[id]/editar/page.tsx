import { notFound } from "next/navigation";
import { z } from "zod";
import { getCourse, listPrograms } from "../../data";
import { CourseForm } from "../../forms";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Editar curso" };

export default async function EditarCursoPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { id } = await params;
  const course = z.uuid().safeParse(id).success ? await getCourse(id) : null; // o RLS só devolve para quem cuida do Ensinai
  if (!course) notFound();
  return (
    <>
      <PageHeader title={course.program_id ? "Editar disciplina" : "Editar curso"} description={course.title} />
      <Card><CourseForm course={course} programs={await listPrograms(me.org.id)} /></Card>
    </>
  );
}
