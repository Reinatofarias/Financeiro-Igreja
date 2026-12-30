import { churchTitle } from "@/lib/church-server";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { getPublicCourse } from "../data";
import { ChurchPage } from "@/components/church-page";
import { LessonContent } from "@/components/lesson";
import { buttonStyles } from "@/components/ui";
import { isOpen } from "@/lib/courses";

type Props = { params: Promise<{ slug: string; aula: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { slug, aula } = await params;
  const lesson = (await getPublicCourse(slug))?.list.find((l) => l.id === aula);
  return { title: await churchTitle(`${lesson?.title ?? "Aula"}, Ensinai`) };
}

/** Aula de um curso aberto: qualquer pessoa assiste. */
export default async function AulaAbertaPage({ params }: Props) {
  const { slug, aula } = await params;
  const course = await getPublicCourse(slug);
  const open = course?.list.filter(isOpen) ?? [];
  const i = open.findIndex((l) => l.id === aula);
  if (!course || i < 0) notFound();
  const next = open[i + 1];
  return (
    <ChurchPage wide>
      <div className="space-y-5">
        <header><p className="text-sm text-muted">{course.title}</p><h1 className="text-2xl font-semibold tracking-tight">{open[i].title}</h1></header>
        <LessonContent lesson={open[i]} files={`/360/curso/${slug}/arquivo`} />
        <div className="flex flex-wrap gap-2">
          {next && <Link href={`/360/curso/${slug}/${next.id}`} className={buttonStyles.primary}>Próxima aula</Link>}
          <Link href={`/360/curso/${slug}`} className={buttonStyles.secondary}>Voltar ao curso</Link>
        </div>
      </div>
    </ChurchPage>
  );
}
