import Link from "next/link";
import { notFound } from "next/navigation";
import { listCourses, listPrograms, listThreads, teaches } from "./data";
import { Badge, ButtonLink, Card, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { disciplinesLabel, lessonsLabel } from "@/lib/courses";

export const metadata = { title: "Ensinai" };

const students = (n: number) => (n === 1 ? "1 aluno" : `${n} alunos`);
type Item = { id: string; href: string; title: string; info: string; published: boolean };

const List = ({ items }: { items: Item[] }) => (
  <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
    {items.map((i) => (
      <li key={i.id}>
        <Link href={i.href} className="flex items-center gap-4 px-4 py-3.5 transition hover:bg-bg">
          <span className="min-w-0 flex-1">
            <span className="block font-medium">{i.title}</span>
            <span className="block truncate text-xs text-muted">{i.info}</span>
          </span>
          {i.published ? <Badge tone="good">No site</Badge> : <Badge tone="warn">Fora do site</Badge>}
        </Link>
      </li>
    ))}
  </ul>
);

export default async function EnsinaiPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await teaches(me))) notFound();
  const [all, programs, waiting] = await Promise.all([listCourses(me.org.id), listPrograms(me.org.id), listThreads(me.org.id)]);
  const courses = all?.filter((c) => !c.program_id);
  return (
    <>
      <PageHeader title="Ensinai" description="Formações e cursos com aulas, alunos e notas." actions={<>
        <ButtonLink href="/360/ensinai/novo">Novo curso</ButtonLink>
        <ButtonLink href="/360/ensinai/formacao/nova" variant="secondary">Nova formação</ButtonLink>
      </>} />
      {waiting.length > 0 && (
        <Card title={waiting.length === 1 ? "1 aluno espera resposta" : `${waiting.length} conversas esperam resposta`}>
          <ul className="divide-y divide-line">
            {waiting.map((t) => (
              <li key={`${t.lesson.id} ${t.student.id}`}>
                <Link href={`/360/ensinai/${t.course.id}#perguntas`} className="flex min-h-12 items-center gap-3 py-2 text-sm hover:underline">
                  <span className="min-w-0 flex-1"><span className="block font-medium">{t.student.full_name}</span><span className="block truncate text-xs text-muted">{t.course.title}, {t.lesson.title}</span></span>
                  <span className="text-brand">Responder</span>
                </Link>
              </li>
            ))}
          </ul>
        </Card>
      )}
      {!all ? <EmptyState title="Não foi possível carregar os cursos." /> : !courses?.length && !programs.length ? (
        <EmptyState title="Nenhum curso ainda.">Crie um curso avulso ou uma formação, que junta várias disciplinas com uma inscrição só.</EmptyState>
      ) : (
        <>
          {programs.length > 0 && (
            <section className="space-y-3">
              <h2 className="text-lg font-semibold">Formações</h2>
              <List items={programs.map((p) => ({ id: p.id, href: `/360/ensinai/formacao/${p.id}`, title: p.title, info: `${disciplinesLabel(p.courses)}, ${students(p.students)}`, published: p.published }))} />
            </section>
          )}
          {!!courses?.length && (
            <section className="space-y-3">
              {programs.length > 0 && <h2 className="text-lg font-semibold">Cursos avulsos</h2>}
              <List items={courses.map((c) => ({ id: c.id, href: `/360/ensinai/${c.id}`, title: c.title, info: `${lessonsLabel(c.lessons)}, ${students(c.students)}`, published: c.published }))} />
            </section>
          )}
        </>
      )}
    </>
  );
}
