import { notFound } from "next/navigation";
import { z } from "zod";
import { getProgram, listCourses, listProgramStudents } from "../../data";
import { Disciplines, ProgramStatus, StudentList } from "../../forms";
import { Badge, buttonStyles, ButtonLink, Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { getChurchInfo } from "@/lib/church-server";
import { courseShareText } from "@/lib/courses";
import { env } from "@/lib/env";

export const metadata = { title: "Formação" };

export default async function FormacaoPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { id } = await params;
  const program = z.uuid().safeParse(id).success ? await getProgram(id) : null; // o RLS só devolve para quem cuida do Ensinai
  if (!program) notFound();
  const [voice, listed, students] = await Promise.all([getChurchInfo(), listCourses(me.org.id, id), listProgramStudents(id)]);
  const courses = listed ?? [];
  const url = `${env.churchUrl()}/formacao/${program.slug}`;
  return (
    <>
      <PageHeader title={program.title} description="Formação" actions={<>
        {program.published && <a href={`https://wa.me/?text=${encodeURIComponent(courseShareText(voice.name, program, url))}`} target="_blank" rel="noreferrer" className={buttonStyles.primary}>Divulgar no WhatsApp</a>}
        <ButtonLink href={`/360/ensinai/formacao/${id}/editar`} variant="secondary">Editar</ButtonLink>
      </>} />
      <Card>
        <div className="space-y-4">
          <p className="flex flex-wrap items-center gap-2 text-sm text-muted">
            {program.published ? <Badge tone="good">No site</Badge> : <Badge tone="warn">Fora do site</Badge>}
            {!program.enrollment && <Badge>Inscrições encerradas</Badge>}
            {program.published ? <a href={url} target="_blank" rel="noreferrer" className="break-all text-brand underline">{url.replace(/^https?:\/\//, "")}</a>
              : courses.some((c) => c.published) ? "Publique para a formação aparecer no site." : "Crie uma disciplina, coloque as aulas e libere para os alunos. Depois, publique a formação."}
          </p>
          <ProgramStatus program={program} hasStudents={students.length > 0} empty={!!listed && !courses.length} />
        </div>
      </Card>
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-2">
        <Card title="Disciplinas">
          <div className="space-y-4">
            {!listed ? <p className="text-sm text-muted">Não foi possível carregar as disciplinas.</p> : courses.length > 0 && <Disciplines courses={courses} />}
            <ButtonLink href={`/360/ensinai/novo?formacao=${id}`} variant="secondary">Nova disciplina</ButtonLink>
          </div>
        </Card>
        <Card title={students.length ? `Alunos (${students.length})` : "Alunos"}>
          <StudentList group={{ program: id }} title={program.title} students={students} disciplines={courses.filter((c) => c.published)} base={`${env.churchUrl()}/aluno`} seesPeople={me.isAdmin} />
        </Card>
      </div>
    </>
  );
}
