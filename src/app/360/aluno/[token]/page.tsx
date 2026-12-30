import { getPortal, privateMetadata } from "./data";
import { JoinCourse } from "./forms";
import { ChurchPage } from "@/components/church-page";
import { LessonList } from "@/components/lesson";
import { Badge, buttonStyles } from "@/components/ui";
import { disciplinesLabel, formatGrade, isOpen, isProgram, lessonsLabel, STATUS, type PortalCourse, type Status } from "@/lib/courses";
import { env } from "@/lib/env";

export const generateMetadata = privateMetadata;

const StatusBadge = ({ status }: { status: Status }) => <Badge tone={STATUS[status].tone}>{STATUS[status].label}</Badge>;

/** Andamento, aulas e notas de um curso ou disciplina. */
function Course({ course: c, token }: { course: PortalCourse; token: string }) {
  const seen = c.list.filter((l) => l.seen).length;
  return (
    <>
      <p className="text-sm text-muted">{c.list.length > 0 && seen === c.list.length ? "Você assistiu a todas as aulas." : `Você assistiu a ${seen} de ${lessonsLabel(c.list.length)}.`}</p>
      <div role="progressbar" aria-label={`Andamento em ${c.title}`} aria-valuemin={0} aria-valuemax={c.list.length} aria-valuenow={seen} className="h-2 overflow-hidden rounded-full bg-line">
        <div className="h-full rounded-full bg-brand" style={{ width: `${(100 * seen) / (c.list.length || 1)}%` }} />
      </div>
      <LessonList lessons={c.list} base={`/360/aluno/${token}`} progress />
      {c.grades.length > 0 && (
        <div className="rounded-xl border border-line px-4 py-3">
          <h3 className="mb-1 text-sm font-semibold">Notas</h3>
          <ul className="divide-y divide-line text-sm">
            {c.grades.map((g, i) => (
              <li key={i} className="py-2">
                <p className="flex justify-between gap-3"><span>{g.title}</span><span className="num font-medium">{g.grade === null ? <span className="font-normal text-muted">ainda sem nota</span> : `${formatGrade(g.grade)} de ${formatGrade(g.max)}`}</span></p>
                {g.comment && <p className="mt-1 whitespace-pre-line text-muted">{g.comment}</p>}
              </li>
            ))}
            {c.result.average !== null && (
              <li className="flex justify-between gap-3 py-2 font-semibold"><span>Média{c.result.passing !== null && <span className="font-normal text-muted">, para passar {formatGrade(c.result.passing)}</span>}</span><span className="num">{formatGrade(c.result.average)}</span></li>
            )}
          </ul>
        </div>
      )}
    </>
  );
}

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
        {portal.programs.map((p) => {
          const disciplines = portal.courses.filter((c) => c.in === p.slug);
          const current = disciplines.find((c) => c.list.some((l) => isOpen(l) && !l.seen)) ?? disciplines[0];
          return (
            <section key={p.slug} className="space-y-4">
              <div className="flex flex-wrap items-center gap-2"><h2 className="text-lg font-semibold">{p.title}</h2><StatusBadge status={p.status} /></div>
              {disciplines.length > 0 && (
                <div className="rounded-xl border border-line px-4 py-3">
                  <h3 className="mb-1 text-sm font-semibold">Boletim</h3>
                  <ul className="divide-y divide-line text-sm">
                    {disciplines.map((c) => (
                      <li key={c.slug} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2">
                        <span className="min-w-0 flex-1 basis-32">{c.title}</span>
                        <span className="num font-medium">{c.result.average === null ? <span className="font-normal text-muted">sem nota</span> : formatGrade(c.result.average)}</span>
                        <StatusBadge status={c.result.status} />
                      </li>
                    ))}
                  </ul>
                </div>
              )}
              {disciplines.map((c) => (
                <details key={c.slug} open={c === current} className="rounded-xl border border-line px-4">
                  <summary className="flex min-h-12 cursor-pointer items-center gap-3 py-2 font-medium"><span className="min-w-0 flex-1">{c.title}</span>{c.list.some((l) => l.answered) && <Badge tone="info">Nova resposta</Badge>}</summary>
                  <div className="space-y-3 pb-4"><Course course={c} token={token} /></div>
                </details>
              ))}
              {!disciplines.length && <p className="text-sm text-muted">As disciplinas ainda não foram liberadas.</p>}
            </section>
          );
        })}
        {portal.courses.filter((c) => !c.in).map((c) => (
          <section key={c.slug} className="space-y-3">
            <div className="flex flex-wrap items-center gap-2"><h2 className="text-lg font-semibold">{c.title}</h2>{c.result.status !== "cursando" && <StatusBadge status={c.result.status} />}</div>
            <Course course={c} token={token} />
          </section>
        ))}
        {portal.others.length > 0 && (
          <section>
            <h2 className="mb-2 text-lg font-semibold">Inscrições abertas</h2>
            <ul className="divide-y divide-line">
              {portal.others.map((c) => <li key={`${isProgram(c)} ${c.slug}`} className="flex items-center gap-3 py-3"><div className="min-w-0 flex-1"><p className="font-medium">{c.title}</p><p className="text-xs text-muted">{isProgram(c) ? `Formação com ${disciplinesLabel(c.disciplines)}` : lessonsLabel(c.lessons)}</p></div><JoinCourse token={token} slug={c.slug} title={c.title} program={isProgram(c)} /></li>)}
            </ul>
          </section>
        )}
        {!novo && save}
      </div>
    </ChurchPage>
  );
}
