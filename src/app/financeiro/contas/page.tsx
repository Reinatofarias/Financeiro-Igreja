import type { Metadata } from "next";
import Link from "next/link";
import { requireContext } from "@/lib/auth/context";
import { createClient } from "@/lib/supabase/server";
import { ACCOUNT_KIND_LABEL, PROVIDER_LABEL } from "@/lib/finance/lookups";
import type { AccountBalance } from "@/lib/finance/reports";
import { formatDateBR, todayIn } from "@/lib/dates";
import { Badge, Card, EmptyState, Money, PageHeader, Table } from "@/components/ui";
import { NewAccountForm } from "./account-forms";

export const metadata: Metadata = { title: "Contas e saldos" };

export default async function AccountsPage() {
  const ctx = await requireContext();
  const supabase = await createClient();
  const [{ data }, { data: summary }, { data: integrations }] = await Promise.all([
    supabase.rpc("account_balances", { p_org: ctx.org.id, p_as_of: null }),
    supabase.rpc("balance_summary", { p_org: ctx.org.id, p_as_of: null }).single(),
    supabase.from("integrations").select("financial_account_id, enabled, last_status").eq("organization_id", ctx.org.id),
  ]);
  const integ = new Map((integrations ?? []).map((i) => [i.financial_account_id as string, i]));
  const rows = (data ?? []) as AccountBalance[];
  const s = summary as { total_cents: number; in_transit_cents: number } | null;

  return (
    <>
      <PageHeader title="Contas e saldos" description="Cada conta tem saldo e histórico próprios. Os saldos abaixo são calculados pelo sistema." />
      {rows.length === 0 ? (
        <EmptyState title="Nenhuma conta cadastrada">Cadastre as contas Mercado Pago, Cora, PagBank e o caixa físico.</EmptyState>
      ) : (
        <>
        {/* Celular: cartões com o saldo à vista */}
        <div className="space-y-2 sm:hidden">
          <div className="rounded-xl bg-gradient-to-br from-brand to-brand-deep p-4 text-white shadow-md">
            <p className="text-xs font-medium uppercase tracking-wide text-white/70">Saldo consolidado</p>
            <p className="mt-1 text-3xl font-semibold tracking-tight"><Money cents={s?.total_cents ?? 0} /></p>
            {s && s.in_transit_cents !== 0 && <p className="mt-1 text-xs text-white/70">Inclui <Money cents={s.in_transit_cents} /> em trânsito</p>}
          </div>
          <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
            {rows.map((r) => (
              <li key={r.account_id}>
                <Link href={`/financeiro/contas/${r.account_id}`} className={`flex items-center justify-between gap-3 px-4 py-3 active:bg-bg ${r.is_active ? "" : "text-muted"}`}>
                  <div className="min-w-0">
                    <p className="truncate font-medium">{r.name}</p>
                    <p className="mt-0.5 truncate text-xs text-muted">
                      {ACCOUNT_KIND_LABEL[r.kind as keyof typeof ACCOUNT_KIND_LABEL]} · último movimento {formatDateBR(r.last_movement)}
                    </p>
                    {(r.provider !== "manual" || !r.is_active) && (
                      <div className="mt-1.5 flex gap-1">
                        {r.provider !== "manual" && <IntegrationBadge provider={r.provider} integ={integ.get(r.account_id)} />}
                        {!r.is_active && <Badge>Desativada</Badge>}
                      </div>
                    )}
                  </div>
                  <Money className="shrink-0 font-semibold" cents={r.balance_cents} />
                </Link>
              </li>
            ))}
          </ul>
        </div>
        <div className="hidden sm:block">
        <Table>
          <thead>
            <tr><th>Conta</th><th>Tipo</th><th>Integração</th><th>Último movimento</th><th>Origem do saldo</th><th className="text-right">Saldo atual</th></tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.account_id} className={r.is_active ? "" : "text-muted"}>
                <td><Link className="text-brand underline" href={`/financeiro/contas/${r.account_id}`}>{r.name}</Link>{!r.is_active && <span className="ml-2"><Badge>Desativada</Badge></span>}</td>
                <td>{ACCOUNT_KIND_LABEL[r.kind as keyof typeof ACCOUNT_KIND_LABEL]}</td>
                <td>{PROVIDER_LABEL[r.provider]} {r.provider !== "manual" && <IntegrationBadge provider={r.provider} integ={integ.get(r.account_id)} />}</td>
                <td>{formatDateBR(r.last_movement)}</td>
                <td>Calculado</td>
                <td className="text-right font-medium"><Money cents={r.balance_cents} /></td>
              </tr>
            ))}
          </tbody>
          <tfoot>
            {s && s.in_transit_cents !== 0 && (
              <tr><td colSpan={5}>Transferências em trânsito</td><td className="text-right"><Money cents={s.in_transit_cents} /></td></tr>
            )}
            <tr className="font-semibold"><td colSpan={5}>Saldo consolidado</td><td className="text-right"><Money cents={s?.total_cents ?? 0} /></td></tr>
          </tfoot>
        </Table>
        </div>
        </>
      )}
      {ctx.can.manage && (
        <Card title="Cadastrar conta">
          <NewAccountForm today={todayIn(ctx.org.timezone)} />
        </Card>
      )}
    </>
  );
}

function IntegrationBadge({ provider, integ }: { provider: string; integ?: { enabled: boolean; last_status: string | null } }) {
  if (!integ) return <Badge>{provider === "mercado_pago" ? "Não conectada" : "Por arquivo (OFX)"}</Badge>;
  if (!integ.enabled) return <Badge>Desligada</Badge>;
  if (integ.last_status === "erro") return <Badge tone="bad">Conectada · com erro</Badge>;
  if (integ.last_status === "aguardando") return <Badge tone="warn">Conectada · aguardando</Badge>;
  return <Badge tone="good">Conectada</Badge>;
}
