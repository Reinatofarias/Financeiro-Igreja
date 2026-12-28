import type { Metadata } from "next";
import { z } from "zod";
import { AnswerForm, SwapForm, UnavailableForm, type Swap } from "./answer-form";
import { AuthCard } from "@/components/auth-card";
import { LinkReminders } from "@/components/reminders";
import { buttonStyles } from "@/components/ui";
import { longDate } from "@/lib/dates";
import { safeUrl, type RosterStatus, type Song } from "@/lib/roster";
import { createAdminClient } from "@/lib/supabase/admin";
import { createClient } from "@/lib/supabase/server";

// Aberta pelo link do WhatsApp, sem login. Nada pessoal no título, que aparece na prévia da conversa.
export const metadata: Metadata = {
  title: "Confirmar escala",
  description: "Veja o dia, a função e confirme se você pode.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
};

type Invite = {
  church: string;
  sector: string;
  title: string;
  date: string;
  time: string;
  role: string;
  notes: string | null;
  songs: Song[];
  first_name: string;
  status: RosterStatus;
  open: boolean;
  today: string;
  unavailable: string[];
};

export default async function ConfirmarEscalaPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const valid = z.uuid().safeParse(token).success;
  const { data } = valid ? await (await createClient()).rpc("roster_by_token", { p_token: token }) : { data: null };
  const r = data as Invite | null;
  if (!r) {
    return (
      <AuthCard title="Escala não encontrada">
        <p className="text-sm text-muted">O link pode ter sido trocado ou a escala mudou. Fale com o líder do seu setor.</p>
      </AuthCard>
    );
  }
  const { data: swap } = r.open && r.status === "recusado" ? await createAdminClient().rpc("roster_swap", { p_token: token }) : { data: null };
  return (
    <AuthCard title={`Olá, ${r.first_name}!`} subtitle={`Você está na escala de ${r.sector}.`}>
      <div className="space-y-6">
        <dl className="space-y-3">
          <div>
            <dt className="text-xs text-muted">{r.title}</dt>
            <dd className="text-lg font-semibold first-letter:uppercase">{longDate(r.date)}, às {r.time}</dd>
          </div>
          <div>
            <dt className="text-xs text-muted">Sua função</dt>
            <dd className="text-lg font-semibold">{r.role}</dd>
          </div>
        </dl>
        {r.open ? <AnswerForm token={token} status={r.status} /> : <p className="rounded-xl bg-bg p-4 text-sm text-muted">Esta escala já passou.</p>}
        {swap && <SwapForm token={token} swap={swap as Swap} />}
        {r.open && r.status !== "recusado" && (
          <section className="space-y-2" aria-label="Lembretes">
            <LinkReminders token={token} kind="escala" />
            <a href={`/360/escala/${token}/agenda`} className={`${buttonStyles.secondary} w-full`}>Colocar na agenda do celular</a>
          </section>
        )}
        {r.songs.length > 0 && (
          <section>
            <h2 className="text-sm font-semibold">Músicas</h2>
            <ol className="mt-2 list-decimal space-y-1.5 pl-5 text-sm">
              {r.songs.map((s, i) => (
                <li key={i}>
                  {safeUrl(s.url) ? <a href={safeUrl(s.url)} target="_blank" rel="noreferrer" className="text-brand underline">{s.title}</a> : s.title}
                  {s.key && <span className="text-muted"> · tom {s.key}</span>}
                </li>
              ))}
            </ol>
          </section>
        )}
        {r.notes && (
          <section>
            <h2 className="text-sm font-semibold">Recado do líder</h2>
            <p className="mt-1 whitespace-pre-line text-sm text-muted">{r.notes}</p>
          </section>
        )}
        {r.open && (
          <details className="border-t border-line pt-4" open={r.unavailable.length > 0}>
            <summary className="min-h-8 cursor-pointer text-sm font-semibold">Avisar outros dias em que não posso</summary>
            <div className="mt-3"><UnavailableForm token={token} dates={r.unavailable} today={r.today} /></div>
          </details>
        )}
      </div>
    </AuthCard>
  );
}
