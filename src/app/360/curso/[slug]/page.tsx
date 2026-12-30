import { churchTitle, getChurchInfo } from "@/lib/church-server";
import type { Metadata } from "next";
import Link from "next/link";
import { getPublicCourse } from "./data";
import { EnrollForm } from "./form";
import { ChurchPage } from "@/components/church-page";
import { LessonList } from "@/components/lesson";
import { buttonStyles } from "@/components/ui";

type Props = { params: Promise<{ slug: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const c = await getPublicCourse((await params).slug);
  if (!c) return { title: await churchTitle("Ensinai"), robots: { index: false } };
  const { name } = await getChurchInfo();
  const title = `${c.title} | Ensinai, ${name}`;
  const description = c.description?.slice(0, 160) ?? `Curso do Ensinai, o ensino bíblico da ${name}.`;
  return { title: { absolute: title }, description, openGraph: { title, description, locale: "pt_BR", type: "website" } };
}

export default async function CursoPublicoPage({ params }: Props) {
  const c = await getPublicCourse((await params).slug);
  if (!c) {
    return (
      <ChurchPage>
        <h1 className="text-2xl font-semibold tracking-tight">Curso não encontrado</h1>
        <p className="mb-4 mt-1 text-sm text-muted">Ele pode ter saído do ar. Veja os cursos abertos no Ensinai.</p>
        <a href="/ensinai" className={buttonStyles.secondary}>Ver os cursos</a>
      </ChurchPage>
    );
  }
  return (
    <ChurchPage>
      <div className="space-y-6">
        <header>
          <h1 className="text-2xl font-semibold tracking-tight">{c.title}</h1>
          {c.teacher && <p className="mt-1 text-sm text-muted">Com {c.teacher}</p>}
          {c.description && <p className="mt-4 whitespace-pre-line text-sm text-muted">{c.description}</p>}
        </header>
        <section>
          <h2 className="mb-3 text-lg font-semibold">{c.open ? "Assista às aulas" : "O que você vai estudar"}</h2>
          <LessonList lessons={c.list} base={c.open ? `/360/curso/${c.slug}` : undefined} />
        </section>
        {c.program && (
          <div className="space-y-3 border-t border-line pt-5">
            <p className="text-sm">Esta disciplina faz parte da formação <strong className="font-semibold">{c.program.title}</strong>.</p>
            <Link href={`/360/formacao/${c.program.slug}`} className={`${buttonStyles.primary} min-h-12 w-full`}>Ver a formação</Link>
          </div>
        )}
        {c.enrollment ? <div className="border-t border-line pt-5"><EnrollForm slug={c.slug} /></div>
          : !c.open && !c.program && <p role="status" className="rounded-xl bg-bg p-4 text-sm font-medium">As inscrições estão encerradas.</p>}
      </div>
    </ChurchPage>
  );
}
