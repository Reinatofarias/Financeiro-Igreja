import type { Metadata } from "next";
import { z } from "zod";
import { AutoRefresh } from "@/components/auto-refresh";
import { ChurchPage } from "@/components/church-page";
import { LinkReminders } from "@/components/reminders";
import { Badge } from "@/components/ui";
import { churchTitle } from "@/lib/church-server";
import { createAdminClient } from "@/lib/supabase/admin";

// Nada pessoal no título, que aparece na prévia da conversa.
export const generateMetadata = async (): Promise<Metadata> => ({
  title: await churchTitle("Kids"),
  description: "Acompanhe as crianças no Kids.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
});

type Family = { guardian: string; kids: { name: string; number: number | null; in_at: string | null; out_at: string | null; code: string | null; called: boolean }[] };
const hour = (iso: string) => new Intl.DateTimeFormat("pt-BR", { hour: "2-digit", minute: "2-digit", timeZone: "America/Recife" }).format(new Date(iso));

export default async function FamiliaPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const { data } = z.uuid().safeParse(token).success ? await createAdminClient().rpc("kid_family", { p_token: token }) : { data: null };
  const family = data as Family | null;
  if (!family) {
    return (
      <ChurchPage>
        <h1 className="text-2xl font-semibold tracking-tight">Link não encontrado</h1>
        <p className="mt-1 text-sm text-muted">Ele pode ter mudado junto com o telefone do cadastro. Peça outro à equipe do Kids.</p>
      </ChurchPage>
    );
  }
  const called = family.kids.filter((k) => k.called);
  return (
    <ChurchPage>
      <AutoRefresh seconds={20} />
      <div className="space-y-5">
        <header>
          <p className="text-sm text-muted">Kids</p>
          <h1 className="text-2xl font-semibold tracking-tight">Olá, {family.guardian}!</h1>
        </header>
        {called.length > 0 && <p role="alert" className="rounded-xl bg-brand p-4 font-medium text-brand-ink">A sala está chamando você. É sobre {called.map((k) => k.name).join(" e ")}.</p>}
        <ul className="space-y-3">
          {family.kids.map((k, i) => (
            <li key={i} className="rounded-xl border border-line p-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <p className="text-lg font-semibold">{k.name}</p>
                {k.code ? <Badge tone="good">Na sala</Badge> : k.out_at ? <Badge>Já saiu</Badge> : <Badge>Não está no Kids agora</Badge>}
              </div>
              {k.in_at && <p className="mt-1 text-sm text-muted">Entrou às {hour(k.in_at)}{k.out_at && ` e saiu às ${hour(k.out_at)}`}</p>}
              {k.code && (
                <dl className="mt-3 grid grid-cols-2 gap-3 rounded-lg bg-bg p-3">
                  {k.number && <div><dt className="text-sm text-muted">Número</dt><dd className="num text-3xl font-semibold text-brand">{k.number}</dd></div>}
                  <div><dt className="text-sm text-muted">Código para buscar</dt><dd className="num text-3xl font-semibold tracking-[0.15em] text-brand">{k.code}</dd></div>
                </dl>
              )}
            </li>
          ))}
        </ul>
        <LinkReminders token={token} kind="kids" fallback={<p className="rounded-xl bg-bg p-4 text-sm">Neste celular os avisos não chegam. Deixe esta página aberta durante o culto: ela se atualiza sozinha. Se a sala chamar, o aviso aparece aqui em cima.</p>} />
        <p className="text-sm text-muted">Mostre o código só para a equipe, na saída. Mande este link apenas para quem cuida das crianças.</p>
      </div>
    </ChurchPage>
  );
}
