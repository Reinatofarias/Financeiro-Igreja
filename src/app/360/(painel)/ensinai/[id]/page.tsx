import { getChurchInfo } from "@/lib/church-server";
import { notFound } from "next/navigation";
import { z } from "zod";
import Link from "next/link";
import { getCourse, getProgram, listAssessments, listLessons, listStudents, listThreads } from "../data";
import { CourseStatus, Grades, LessonEditor, Questions, StudentList } from "../forms";
import { Badge, buttonStyles, ButtonLink, Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { courseShareText } from "@/lib/courses";
import { todayIn } from "@/lib/dates";
import { env } from "@/lib/env";

export const metadata = { title: "Curso" };

export default async function CursoPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  const voice = await getChurchInfo();
  if (!me.ready) return null;
  const { id } = await params;
  const course = z.uuid().safeParse(id).success ? await getCourse(id) : null; // o RLS só devolve para quem cuida do Ensinai
  if (!course) notFound();
  const [lessons, students, assessments, threads, program] = await Promise.all([
    listLessons(id), listStudents(id), listAssessments(id), listThreads(me.org.id, id), course.program_id ? getProgram(course.program_id) : null,
  ]);
  const base = `${env.churchUrl()}/aluno`;
  const url = `${env.churchUrl()}/curso/${course.slug}`;
  return (
    <>
      <PageHeader title={course.title} description={course.teacher ? `Com ${course.teacher}` : undefined} actions={<>
        {course.published && !program && <a href={`https://wa.me/?text=${encodeURIComponent(courseShareText(voice.name, course, url))}`} target="_blank" rel="noreferrer" className={buttonStyles.primary}>Divulgar no WhatsApp</a>}
        <ButtonLink href={`/360/ensinai/${id}/editar`} variant="secondary">Editar</ButtonLink>
      </>} />
      <Card>
        <div className="space-y-4">
          {program && <p className="text-sm text-muted">Disciplina da formação <Link href={`/360/ensinai/formacao/${program.id}`} className="font-medium text-brand underline">{program.title}</Link></p>}
          <p className="flex flex-wrap items-center gap-2 text-sm text-muted">
            {course.published ? <Badge tone="good">{program ? "Liberada" : "No site"}</Badge> : <Badge tone="warn">{program ? "Fora do ar" : "Fora do site"}</Badge>}
            {course.finished && <Badge tone="good">{program ? "Encerrada" : "Encerrado"}</Badge>}
            {!program && !course.enrollment && <Badge>Inscrições encerradas</Badge>}
            {course.open_lessons && <Badge tone="info">Aulas abertas a todos</Badge>}
            {course.published ? !program && <a href={url} target="_blank" rel="noreferrer" className="break-all text-brand underline">{url.replace(/^https?:\/\//, "")}</a> : lessons.length ? program ? "Confira as aulas e libere para os alunos." : "Confira as aulas e publique para o curso aparecer no site." : "Coloque a primeira aula para poder publicar."}
          </p>
          <CourseStatus course={course} hasStudents={students.length > 0} />
        </div>
      </Card>
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-2">
        <Card title="Aulas"><LessonEditor course={id} lessons={lessons} today={todayIn(me.org.timezone)} /></Card>
        <div className="space-y-5">
          {threads.length > 0 && <div id="perguntas" className="scroll-mt-20"><Card title="Perguntas dos alunos"><Questions timezone={me.org.timezone} threads={threads} base={base} /></Card></div>}
          <Card title={students.length ? `Alunos (${students.length})` : "Alunos"}><StudentList group={{ course: id, managed: !!program }} title={course.title} students={students} lessons={lessons.length} base={base} seesPeople={me.isAdmin} /></Card>
          <Card title="Avaliações e notas"><Grades course={id} assessments={assessments} students={students} /></Card>
        </div>
      </div>
    </>
  );
}
