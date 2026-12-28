import { churchTitle } from "@/lib/church-server";
import type { Metadata } from "next";
import { cache } from "react";
import { RegistrationForm } from "./form";
import { ChurchPage } from "@/components/church-page";
import { buttonStyles } from "@/components/ui";
import { whenLabel, type PublicEvent } from "@/lib/events";
import { createAdminClient } from "@/lib/supabase/admin";

const getEvent = cache(async (slug: string): Promise<PublicEvent | null> => {
  const { data, error } = await createAdminClient().rpc("event_by_slug", { p_slug: slug });
  if (error) console.error("evento indisponível", error.code);
  return data as PublicEvent | null;
});
type Props = { params: Promise<{ slug: string }> };

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const e = await getEvent((await params).slug);
  if (!e) return { title: await churchTitle("Evento"), robots: { index: false } };
  const title = (await churchTitle(e.title)).absolute;
  const description = [whenLabel(e.starts_at, e.ends_at), e.location].filter(Boolean).join(". ");
  return { title: { absolute: title }, description, openGraph: { title, description, locale: "pt_BR", type: "website" } };
}

export default async function EventoPage({ params }: Props) {
  const e = await getEvent((await params).slug);
  const agenda = <a href="/eventos" className={buttonStyles.secondary}>Ver a agenda</a>;
  if (!e) {
    return (
      <ChurchPage>
        <h1 className="text-2xl font-semibold tracking-tight">Evento não encontrado</h1>
        <p className="mb-4 mt-1 text-sm text-muted">O endereço pode ter mudado. Veja os próximos eventos na agenda.</p>
        {agenda}
      </ChurchPage>
    );
  }
  const closed = e.cancelled ? "Este evento foi cancelado." : e.over ? "Este evento já aconteceu." : e.registration && e.left === 0 ? "As vagas acabaram." : null;
  return (
    <ChurchPage>
      <div className="space-y-6">
        <header>
          <h1 className="text-2xl font-semibold tracking-tight">{e.title}</h1>
          <p className="mt-2 font-medium first-letter:uppercase">{whenLabel(e.starts_at, e.ends_at)}</p>
          {e.location && <p className="mt-1 text-sm"><a href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(e.location)}`} target="_blank" rel="noreferrer" className="text-brand underline">{e.location}</a></p>}
          {e.description && <p className="mt-4 whitespace-pre-line text-sm text-muted">{e.description}</p>}
        </header>
        {closed ? (
          <div className="space-y-4"><p role="status" className="rounded-xl bg-bg p-4 text-sm font-medium">{closed}</p>{agenda}</div>
        ) : e.registration ? (
          <div className="border-t border-line pt-5">
            {e.left !== null && e.left <= 20 && <p className="mb-4 text-sm font-medium text-brand">{e.left === 1 ? "Resta 1 vaga." : `Restam ${e.left} vagas.`}</p>}
            <RegistrationForm slug={e.slug} left={e.left} />
          </div>
        ) : (
          <div className="space-y-4"><p className="rounded-xl bg-bg p-4 text-sm font-medium">Não precisa de inscrição. É só chegar!</p>{agenda}</div>
        )}
      </div>
    </ChurchPage>
  );
}
