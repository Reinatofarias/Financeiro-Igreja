import type { Metadata } from "next";
import { renderSVG } from "uqr";
import { z } from "zod";
import { CheckIn } from "../../(painel)/eventos/forms";
import { CancelTicket } from "./cancel";
import { ChurchPage } from "@/components/church-page";
import { Badge, buttonStyles } from "@/components/ui";
import { peopleLabel, whenLabel, type PublicEvent } from "@/lib/events";
import { env } from "@/lib/env";
import { createAdminClient } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

// Nada pessoal no título, que aparece na prévia da conversa.
export const metadata: Metadata = {
  title: { absolute: "Ingresso | Comunidade Proclamai" },
  description: "Mostre este ingresso na entrada.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
};

type Ticket = { id: string; name: string; people: number; arrived: boolean; event: PublicEvent };

/** O ingresso. Quem cuida do evento, já com login, abre pela câmera e registra a chegada aqui mesmo. */
export default async function IngressoPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const valid = z.uuid().safeParse(token).success;
  const [{ data }, { data: serves }] = valid
    ? await Promise.all([
        createAdminClient().rpc("event_ticket", { p_token: token }),
        (await createClient()).from("event_registrations").select("id").eq("token", token).maybeSingle(), // o RLS só devolve para quem cuida do evento
      ])
    : [{ data: null }, { data: null }];
  const t = data as Ticket | null;
  if (!t) {
    return (
      <ChurchPage>
        <h1 className="text-2xl font-semibold tracking-tight">Ingresso não encontrado</h1>
        <p className="mb-4 mt-1 text-sm text-muted">A inscrição pode ter sido cancelada. Na dúvida, procure a equipe na entrada.</p>
        <a href="/eventos" className={buttonStyles.secondary}>Ver a agenda</a>
      </ChurchPage>
    );
  }
  const url = `${env.churchUrl()}/ingresso/${token}`;
  const e = t.event;
  return (
    <ChurchPage>
      <div className="space-y-5">
        <header>
          <p className="text-sm text-muted">{e.cancelled ? "Evento cancelado" : "Inscrição confirmada"}</p>
          <h1 className="text-2xl font-semibold tracking-tight">{e.title}</h1>
          <p className="mt-1 text-sm first-letter:uppercase">{whenLabel(e.starts_at, e.ends_at)}{e.location && <><br />{e.location}</>}</p>
        </header>
        {serves && !e.cancelled && (
          <section className="rounded-xl border border-brand/30 bg-bg p-4">
            <p className="text-lg font-semibold">{t.name}</p>
            <p className="mb-3 text-sm text-muted">{peopleLabel(t.people)}</p>
            <CheckIn id={t.id} arrived={t.arrived} name={t.name} big />
          </section>
        )}
        {e.cancelled ? (
          <p role="status" className="rounded-xl bg-bg p-4 text-sm font-medium">Este evento foi cancelado. A equipe da igreja pode explicar melhor pelo WhatsApp.</p>
        ) : (
          !serves && (
            <div className="flex flex-col items-center rounded-xl border border-line p-5 text-center">
              <div className="w-56 max-w-full" role="img" aria-label="QR code do ingresso" dangerouslySetInnerHTML={{ __html: renderSVG(url, { border: 1 }) }} />
              <p className="mt-4 text-lg font-semibold">{t.name}</p>
              <p className="text-sm text-muted">{peopleLabel(t.people)}</p>
              {t.arrived && <p className="mt-2"><Badge tone="good">Chegada registrada</Badge></p>}
            </div>
          )
        )}
        {!serves && !e.cancelled && !e.over && !t.arrived && (
          <>
            <p className="text-sm text-muted">Mostre este código na entrada. Para não perder, mande o link para você mesmo ou tire um print. Se perder, basta dizer o seu nome.</p>
            <a href={`https://wa.me/?text=${encodeURIComponent(`Meu ingresso para ${e.title}: ${url}`)}`} target="_blank" rel="noreferrer" className={`${buttonStyles.primary} min-h-12 w-full`}>Guardar no WhatsApp</a>
            <CancelTicket token={token} />
          </>
        )}
      </div>
    </ChurchPage>
  );
}
