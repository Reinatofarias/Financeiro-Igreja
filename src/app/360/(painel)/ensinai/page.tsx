import Link from "next/link";
import { notFound } from "next/navigation";
import { listCourses, teaches } from "./data";
import { Badge, ButtonLink, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { lessonsLabel } from "@/lib/courses";

export const metadata = { title: "Ensinai" };

export default async function EnsinaiPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await teaches(me))) notFound();
  const courses = await listCourses(me.org.id);
  return (
    <>
      <PageHeader title="Ensinai" description="Cursos com aulas em vídeo, alunos e notas." actions={<ButtonLink href="/360/ensinai/novo">Novo curso</ButtonLink>} />
      {!courses?.length ? (
        <EmptyState title={courses ? "Nenhum curso ainda." : "Não foi possível carregar os cursos."}>{courses && "Crie o primeiro, coloque as aulas e publique no site quando estiver pronto."}</EmptyState>
      ) : (
        <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
          {courses.map((c) => (
            <li key={c.id}>
              <Link href={`/360/ensinai/${c.id}`} className="flex items-center gap-4 px-4 py-3.5 transition hover:bg-bg">
                <span className="min-w-0 flex-1">
                  <span className="block truncate font-medium">{c.title}</span>
                  <span className="block truncate text-xs text-muted">{lessonsLabel(c.lessons)}, {c.students === 1 ? "1 aluno" : `${c.students} alunos`}</span>
                </span>
                {c.published ? <Badge tone="good">No site</Badge> : <Badge tone="warn">Fora do site</Badge>}
              </Link>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}
