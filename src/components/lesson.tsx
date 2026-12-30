import Link from "next/link";
import { Badge, buttonStyles } from "@/components/ui";
import { isOpen, type LessonFile, type PublicLesson } from "@/lib/courses";
import { longDate } from "@/lib/dates";

/** O programa do curso. Com `base`, as aulas liberadas viram links. */
export function LessonList({ lessons, base, progress }: { lessons: PublicLesson[]; base?: string; progress?: boolean }) {
  return (
    <ol className="divide-y divide-line rounded-xl border border-line">
      {lessons.map((l, i) => {
        const content = <>
          <span className="num w-6 shrink-0 text-center text-muted">{i + 1}</span>
          <span className="min-w-0 flex-1 basis-32">{l.title}{l.release_on && <span className="block text-xs text-muted">Abre {longDate(l.release_on)}</span>}</span>
          {progress && l.answered && <Badge tone="info">Nova resposta</Badge>}
          {progress && l.seen && <Badge tone="good">Assistida</Badge>}
        </>;
        const row = "flex min-h-12 flex-wrap items-center gap-x-3 gap-y-1 px-3 py-2.5 text-sm";
        return <li key={l.id}>{base && isOpen(l) ? <Link href={`${base}/${l.id}`} className={`${row} font-medium transition hover:bg-bg`}>{content}</Link> : <div className={`${row} text-muted`}>{content}</div>}</li>;
      })}
    </ol>
  );
}

/** Vídeo, áudio, texto e materiais de uma aula. `files` é o endereço que abre os arquivos para quem está lendo. */
export function LessonContent({ lesson, files }: { lesson: PublicLesson; files: string }) {
  const of = (kind: LessonFile["kind"]) => lesson.files?.filter((f) => f.kind === kind) ?? [];
  return (
    <div className="space-y-5">
      {lesson.video && (
        <iframe
          src={`https://www.youtube-nocookie.com/embed/${lesson.video}?rel=0`}
          title={lesson.title}
          // O YouTube só toca se souber o site; a página do aluno não manda o endereço completo, que é pessoal.
          referrerPolicy="strict-origin"
          allow="encrypted-media; picture-in-picture; fullscreen"
          allowFullScreen
          className="aspect-video w-full rounded-xl bg-black"
        />
      )}
      {of("audio").map((f) => (
        <figure key={f.id} className="rounded-xl border border-line p-3">
          <figcaption className="mb-2 text-sm font-medium">{f.name}</figcaption>
          <audio controls preload="none" src={`${files}/${f.id}`} aria-label={f.name} className="w-full" />
        </figure>
      ))}
      {lesson.body && <p className="whitespace-pre-line text-sm leading-relaxed">{lesson.body}</p>}
      {of("pdf").map((f) => <a key={f.id} href={`${files}/${f.id}`} target="_blank" rel="noopener noreferrer" className={`${buttonStyles.secondary} min-h-12 w-full`}><span className="min-w-0 break-words">{f.name}</span><span className="text-muted">PDF</span></a>)}
      {lesson.material && <a href={lesson.material} target="_blank" rel="noopener noreferrer" className={`${buttonStyles.secondary} min-h-12 w-full`}>Abrir o material</a>}
    </div>
  );
}
