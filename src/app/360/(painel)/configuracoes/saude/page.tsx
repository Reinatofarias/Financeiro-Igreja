import Link from "next/link";
import { notFound } from "next/navigation";
import { ResolveForm } from "./resolve-form";
import { Badge, Card, EmptyState, Notice, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { formatDateTimeBR } from "@/lib/dates";
import { placeLabel } from "@/lib/places";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Erros do sistema" };

type Row = { id: string; place: string; kind: string; times: number; last_at: string; resolved_at: string | null };

export default async function SaudePage() {
  const me = await requireChurch();
  if (!me.isAdmin) notFound();
  const { data, error } = await (await createClient()).from("system_errors").select("id, place, kind, times, last_at, resolved_at").eq("organization_id", me.org.id).order("last_at", { ascending: false }).limit(50);
  const rows = (data ?? []) as Row[];
  const open = rows.filter((r) => !r.resolved_at);
  return (
    <>
      <PageHeader title="Erros do sistema" description={<><Link href="/360/configuracoes" className="text-brand underline">Configurações</Link>. Quando algo falha, os administradores com lembretes ativados recebem um aviso no celular, no máximo um a cada seis horas.</>} />
      {error ? <Notice tone="bad">Não foi possível carregar agora. Tente de novo em instantes.</Notice> : !open.length ? <EmptyState title="Tudo certo. Nenhum erro em aberto." /> : (
        <Card title={open.length === 1 ? "1 erro em aberto" : `${open.length} erros em aberto`} actions={<ResolveForm />}>
          <p className="mb-3 text-sm text-muted">Mande um print desta tela para quem cuida do sistema. Depois de resolver, marque aqui.</p>
          <ul className="divide-y divide-line">
            {open.map((r) => (
              <li key={r.id} className="flex items-start gap-3 py-3">
                <div className="min-w-0 flex-1">
                  <p className="font-medium">{placeLabel(r.place)}</p>
                  <p className="break-words text-xs text-muted">Último: {formatDateTimeBR(r.last_at, me.org.timezone)}. Código: {r.kind}, {r.place}</p>
                </div>
                <Badge tone="warn">{r.times === 1 ? "1 vez" : `${r.times} vezes`}</Badge>
              </li>
            ))}
          </ul>
        </Card>
      )}
    </>
  );
}
