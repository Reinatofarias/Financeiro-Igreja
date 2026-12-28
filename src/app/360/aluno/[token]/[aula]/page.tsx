import Link from "next/link";
import { redirect } from "next/navigation";
import { getPortal, privateMetadata } from "../data";
import { MarkLesson } from "../forms";
import { ChurchPage } from "@/components/church-page";
import { LessonContent } from "@/components/lesson";
import { buttonStyles } from "@/components/ui";
import { isOpen } from "@/lib/courses";

export const generateMetadata = privateMetadata;

export default async function AulaDoAlunoPage({ params }: { params: Promise<{ token: string; aula: string }> }) {
  const { token, aula } = await params;
  const portal = await getPortal(token);
  const course = portal?.courses.find((c) => c.list.some((l) => l.id === aula && isOpen(l)));
  if (!course) redirect(`/360/aluno/${encodeURIComponent(token)}`);
  const open = course.list.filter(isOpen);
  const i = open.findIndex((l) => l.id === aula);
  const [lesson, next] = [open[i], open[i + 1]];
  return (
    <ChurchPage wide>
      <div className="space-y-5">
        <header><p className="text-sm text-muted">{course.title}</p><h1 className="text-2xl font-semibold tracking-tight">{lesson.title}</h1></header>
        <LessonContent lesson={lesson} />
        <div className="flex flex-wrap items-start gap-2">
          <MarkLesson token={token} lesson={lesson.id} seen={!!lesson.seen} />
          {next && <Link href={`/360/aluno/${token}/${next.id}`} className={lesson.seen ? buttonStyles.primary : buttonStyles.secondary}>Próxima aula</Link>}
          <Link href={`/360/aluno/${token}`} className={buttonStyles.ghost}>Minhas aulas</Link>
        </div>
      </div>
    </ChurchPage>
  );
}
