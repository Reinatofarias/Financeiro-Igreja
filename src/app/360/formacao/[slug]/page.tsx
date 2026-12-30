import type { Metadata } from "next";
import { EnrollForm } from "../../curso/[slug]/form";
import { getPublicProgram } from "./data";
import { ChurchPage } from "@/components/church-page";
import { buttonStyles } from "@/components/ui";
import { churchTitle, getChurchInfo } from "@/lib/church-server";
import { lessonsLabel } from "@/lib/courses";

type Props = { params: Promise<{ slug: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const p = await getPublicProgram((await params).slug);
  if (!p) return { title: await churchTitle("Ensinai"), robots: { index: false } };
  const { name } = await getChurchInfo();
  const title = `${p.title} | Ensinai, ${name}`;
  const description = p.description?.slice(0, 160) ?? `Formação do Ensinai, o ensino bíblico da ${name}.`;
  return { title: { absolute: title }, description, openGraph: { title, description, locale: "pt_BR", type: "website" } };
}

/** Uma formação: as disciplinas e uma inscrição que vale para todas. */
export default async function FormacaoPublicaPage({ params }: Props) {
  const p = await getPublicProgram((await params).slug);
  if (!p) {
    return (
      <ChurchPage>
        <h1 className="text-2xl font-semibold tracking-tight">Formação não encontrada</h1>
        <p className="mb-4 mt-1 text-sm text-muted">Ela pode ter saído do ar. Veja o que está aberto no Ensinai.</p>
        <a href="/ensinai" className={buttonStyles.secondary}>Ver os cursos</a>
      </ChurchPage>
    );
  }
  return (
    <ChurchPage>
      <div className="space-y-6">
        <header>
          <h1 className="text-2xl font-semibold tracking-tight">{p.title}</h1>
          {p.description && <p className="mt-4 whitespace-pre-line text-sm text-muted">{p.description}</p>}
        </header>
        <section>
          <h2 className="mb-3 text-lg font-semibold">Disciplinas</h2>
          <ol className="divide-y divide-line rounded-xl border border-line">
            {p.list.map((c, i) => (
              <li key={c.slug} className="flex gap-3 px-3 py-3 text-sm">
                <span className="num w-6 shrink-0 text-center text-muted">{i + 1}</span>
                <div className="min-w-0 flex-1">
                  <p className="font-medium">{c.title}</p>
                  <p className="text-xs text-muted">{[c.teacher && `Com ${c.teacher}`, lessonsLabel(c.lessons)].filter(Boolean).join(", ")}</p>
                  {c.description && <p className="mt-1 whitespace-pre-line text-muted">{c.description}</p>}
                </div>
              </li>
            ))}
          </ol>
        </section>
        {p.enrollment ? <div className="border-t border-line pt-5"><EnrollForm slug={p.slug} program /></div>
          : <p role="status" className="rounded-xl bg-bg p-4 text-sm font-medium">As inscrições estão encerradas.</p>}
      </div>
    </ChurchPage>
  );
}
