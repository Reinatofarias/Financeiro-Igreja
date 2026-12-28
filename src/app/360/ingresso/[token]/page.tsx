import { churchTitle } from "@/lib/church-server";
import type { Metadata } from "next";
import { renderSVG } from "uqr";
import { z } from "zod";
import { CheckIn } from "../../(painel)/eventos/forms";
import { CancelTicket } from "./cancel";
import { ChurchPage } from "@/components/church-page";
import { Badge, buttonStyles } from "@/components/ui";
import { peopleLabel, whenLabel } from "@/lib/events";
import { env } from "@/lib/env";
import { createAdminClient } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";
import type { TicketList } from "@/lib/ticket-email";

// Nada pessoal no título, que aparece na prévia da conversa.
export const generateMetadata = async (): Promise<Metadata> => ({
  title: await churchTitle("Ingresso"),
  description: "Mostre este ingresso na entrada.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
});

/** Um ingresso, ou todos os da mesma inscrição. Quem cuida do evento, já com login, abre pela câmera e registra a chegada aqui mesmo. */
export default async function IngressoPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const valid = z.uuid().safeParse(token).success;
  const [{ data }, { data: own }] = valid
    ? await Promise.all([
        createAdminClient().rpc("event_tickets", { p_token: token }),
        (await createClient()).from("event_registrations").select("id").or(`token.eq.${token},group_id.eq.${token}`).limit(1), // o RLS só devolve para quem cuida do evento
      ])
    : [{ data: null }, { data: null }];
  const list = data as TicketList | null;
  const serves = !!own?.length;
  if (!list) {
    return (
      <ChurchPage>
        <h1 className="text-2xl font-semibold tracking-tight">Ingresso não encontrado</h1>
        <p className="mb-4 mt-1 text-sm text-muted">A inscrição pode ter sido cancelada. Na dúvida, procure a equipe na entrada.</p>
        <a href="/eventos" className={buttonStyles.secondary}>Ver a agenda</a>
      </ChurchPage>
    );
  }
  const { event: e, tickets } = list;
  const link = (t: string) => `${env.churchUrl()}/ingresso/${t}`;
  const many = tickets.length > 1;
  const waiting = !serves && !e.cancelled && !e.over && tickets.some((t) => !t.arrived);
  return (
    <ChurchPage>
      <div className="space-y-5">
        <header>
          <p className="text-sm text-muted">{e.cancelled ? "Evento cancelado" : "Inscrição confirmada"}</p>
          <h1 className="text-2xl font-semibold tracking-tight">{e.title}</h1>
          <p className="mt-1 text-sm first-letter:uppercase">{whenLabel(e.starts_at, e.ends_at)}{e.location && <><br />{e.location}</>}</p>
        </header>
        {waiting && list.emailed && <p role="status" className="rounded-xl bg-bg p-4 text-sm">{many ? "Os ingressos também foram" : "O ingresso também foi"} para o seu e-mail. Se não achar, olhe no spam.</p>}
        {e.cancelled && <p role="status" className="rounded-xl bg-bg p-4 text-sm font-medium">Este evento foi cancelado. A equipe da igreja pode explicar melhor pelo WhatsApp.</p>}
        {!e.cancelled && tickets.map((t) => serves ? (
          <section key={t.id} className="rounded-xl border border-brand/30 bg-bg p-4">
            <p className="text-lg font-semibold">{t.name}</p>
            {t.people > 1 && <p className="text-sm text-muted">{peopleLabel(t.people)}</p>}
            <div className="mt-3"><CheckIn id={t.id} arrived={t.arrived} name={t.name} big /></div>
          </section>
        ) : (
          <section key={t.id} className="flex flex-col items-center rounded-xl border border-line p-5 text-center">
            <div className="w-56 max-w-full" role="img" aria-label={`QR code do ingresso de ${t.name}`} dangerouslySetInnerHTML={{ __html: renderSVG(link(t.token), { border: 1 }) }} />
            <p className="mt-4 text-lg font-semibold">{t.name}</p>
            {t.people > 1 && <p className="text-sm text-muted">{peopleLabel(t.people)}</p>}
            {t.arrived && <p className="mt-2"><Badge tone="good">Chegada registrada</Badge></p>}
            {many && !t.arrived && !e.over && (
              <div className="mt-3 space-y-2">
                <a href={`https://wa.me/?text=${encodeURIComponent(`Ingresso de ${t.name} para ${e.title}: ${link(t.token)}`)}`} target="_blank" rel="noreferrer" className={buttonStyles.secondary}>Mandar só este</a>
                <CancelTicket token={t.token} label={`${t.name.split(" ")[0]} não vai mais`} />
              </div>
            )}
          </section>
        ))}
        {waiting && (
          <>
            <p className="text-sm text-muted">{many ? "Mostre o código de cada pessoa na entrada." : "Mostre este código na entrada."} Se perder, basta dizer o nome.</p>
            <a href={`https://wa.me/?text=${encodeURIComponent(`${many ? "Ingressos" : "Meu ingresso"} para ${e.title}: ${link(token)}`)}`} target="_blank" rel="noreferrer" className={`${buttonStyles.primary} min-h-12 w-full`}>Guardar no WhatsApp</a>
            {!many && <CancelTicket token={tickets[0].token} />}
          </>
        )}
      </div>
    </ChurchPage>
  );
}
