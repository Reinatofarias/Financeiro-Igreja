import Link from "next/link";
import { Badge, buttonStyles } from "@/components/ui";
import { isOpen, type PublicLesson } from "@/lib/courses";
import { longDate } from "@/lib/dates";

/** O programa do curso. Com `base`, as aulas liberadas viram links. */
export function LessonList({ lessons, base, progress }: { lessons: PublicLesson[]; base?: string; progress?: boolean }) {
  return (
    <ol className="divide-y divide-line rounded-xl border border-line">
      {lessons.map((l, i) => {
        const content = <>
          <span className="num w-6 shrink-0 text-center text-muted">{i + 1}</span>
          <span className="min-w-0 flex-1">{l.title}{l.release_on && <span className="block text-xs text-muted">Abre {longDate(l.release_on)}</span>}</span>
          {progress && l.seen && <Badge tone="good">Assistida</Badge>}
        </>;
        const row = "flex min-h-12 items-center gap-3 px-3 py-2.5 text-sm";
        return <li key={l.id}>{base && isOpen(l) ? <Link href={`${base}/${l.id}`} className={`${row} font-medium transition hover:bg-bg`}>{content}</Link> : <div className={`${row} text-muted`}>{content}</div>}</li>;
      })}
    </ol>
  );
}

/** Vídeo, texto e material de uma aula. */
export function LessonContent({ lesson }: { lesson: PublicLesson }) {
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
      {lesson.body && <p className="whitespace-pre-line text-sm leading-relaxed">{lesson.body}</p>}
      {lesson.material && <a href={lesson.material} target="_blank" rel="noopener noreferrer" className={`${buttonStyles.secondary} min-h-12 w-full`}>Abrir o material</a>}
    </div>
  );
}
