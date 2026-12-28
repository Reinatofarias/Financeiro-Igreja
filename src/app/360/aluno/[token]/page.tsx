import { getPortal, privateMetadata } from "./data";
import { JoinCourse } from "./forms";
import { ChurchPage } from "@/components/church-page";
import { LessonList } from "@/components/lesson";
import { buttonStyles } from "@/components/ui";
import { formatGrade, lessonsLabel } from "@/lib/courses";
import { env } from "@/lib/env";

export const generateMetadata = privateMetadata;

/** Portal do aluno: aulas, andamento e notas. O link é pessoal e dispensa senha. */
export default async function AlunoPage({ params, searchParams }: { params: Promise<{ token: string }>; searchParams: Promise<{ novo?: string }> }) {
  const [{ token }, { novo }] = await Promise.all([params, searchParams]);
  const portal = await getPortal(token);
  if (!portal) {
    return (
      <ChurchPage>
        <h1 className="text-2xl font-semibold tracking-tight">Link não encontrado</h1>
        <p className="mb-4 mt-1 text-sm text-muted">Este link pode ter sido trocado. Peça o novo à equipe do Ensinai.</p>
        <a href="/ensinai" className={buttonStyles.secondary}>Ver os cursos</a>
      </ChurchPage>
    );
  }
  const url = `${env.churchUrl()}/aluno/${token}`;
  const save = <a href={`https://wa.me/?text=${encodeURIComponent(`Meu portal do Ensinai: ${url}`)}`} target="_blank" rel="noreferrer" className={`${novo ? buttonStyles.primary : buttonStyles.secondary} min-h-12 w-full`}>Guardar o link no WhatsApp</a>;
  return (
    <ChurchPage>
      <div className="space-y-8">
        <header>
          <p className="text-sm text-muted">Ensinai, portal do aluno</p>
          <h1 className="text-2xl font-semibold tracking-tight">Olá, {portal.name.split(" ")[0]}!</h1>
        </header>
        {novo && <div role="status" className="space-y-3 rounded-xl bg-bg p-4 text-sm"><p><strong className="font-semibold">Inscrição feita.</strong> Este link é só seu e abre as suas aulas sem senha. Guarde para não perder.</p>{save}</div>}
        {portal.courses.length === 0 && <p className="text-sm text-muted">Nenhum curso no ar para você agora.</p>}
        {portal.courses.map((c) => {
          const seen = c.list.filter((l) => l.seen).length;
          return (
            <section key={c.slug} className="space-y-3">
              <div>
                <h2 className="text-lg font-semibold">{c.title}</h2>
                <p className="text-sm text-muted">{c.list.length > 0 && seen === c.list.length ? "Você assistiu a todas as aulas." : `Você assistiu a ${seen} de ${lessonsLabel(c.list.length)}.`}</p>
              </div>
              <div role="progressbar" aria-label={`Andamento em ${c.title}`} aria-valuemin={0} aria-valuemax={c.list.length} aria-valuenow={seen} className="h-2 overflow-hidden rounded-full bg-line">
                <div className="h-full rounded-full bg-brand" style={{ width: `${(100 * seen) / (c.list.length || 1)}%` }} />
              </div>
              <LessonList lessons={c.list} base={`/360/aluno/${token}`} progress />
              {c.grades.length > 0 && (
                <div className="rounded-xl border border-line px-4 py-3">
                  <h3 className="mb-1 text-sm font-semibold">Notas</h3>
                  <dl className="divide-y divide-line text-sm">
                    {c.grades.map((g, i) => <div key={i} className="flex justify-between gap-3 py-2"><dt>{g.title}</dt><dd className="num font-medium">{g.grade === null ? <span className="font-normal text-muted">ainda sem nota</span> : `${formatGrade(g.grade)} de ${formatGrade(g.max)}`}</dd></div>)}
                  </dl>
                </div>
              )}
            </section>
          );
        })}
        {portal.others.length > 0 && (
          <section>
            <h2 className="mb-2 text-lg font-semibold">Outros cursos abertos</h2>
            <ul className="divide-y divide-line">
              {portal.others.map((c) => <li key={c.slug} className="flex items-center gap-3 py-3"><div className="min-w-0 flex-1"><p className="font-medium">{c.title}</p><p className="text-xs text-muted">{lessonsLabel(c.lessons)}</p></div><JoinCourse token={token} slug={c.slug} title={c.title} /></li>)}
            </ul>
          </section>
        )}
        {!novo && save}
      </div>
    </ChurchPage>
  );
}
