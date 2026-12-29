import Link from "next/link";
import { Card, Money } from "@/components/ui";
import { monthEnd, monthLabel } from "@/lib/dates";
import { formatBRL } from "@/lib/money";

export type StatementMonth = { month: string; income_cents: number; expense_cents: number; lines: number; pending: number };

/** O mês mais recente do extrato em poucas linhas, com o mês anterior ao lado. */
export function MonthSummary({ account, name, months, spent }: { account: string; name: string; months: StatementMonth[]; spent: { category_id: string; category_name: string; total_cents: number }[] }) {
  const [now, before] = months;
  const label = monthLabel(now.month, true);
  const last = monthLabel(before.month, true).split(" ")[0];
  const done = now.lines - now.pending;
  const cells = [
    { title: "Entrou", cents: Number(now.income_cents), was: Number(before.income_cents), tone: "text-income" },
    { title: "Saiu", cents: Number(now.expense_cents), was: Number(before.expense_cents), tone: "text-expense" },
    { title: "Sobrou", cents: Number(now.income_cents) - Number(now.expense_cents), was: Number(before.income_cents) - Number(before.expense_cents), tone: "" },
  ];
  return (
    <Card className="mb-6" title={`Resumo de ${label} · ${name}`} actions={<Link href={`/financeiro/relatorios?inicio=${now.month}&fim=${monthEnd(now.month)}&conta=${account}`} className="inline-flex min-h-10 shrink-0 items-center text-sm font-medium text-brand hover:underline">Ver relatório</Link>}>
      <dl className="grid gap-x-6 gap-y-3 sm:grid-cols-3">
        {cells.map((c) => (
          <div key={c.title}>
            <dt className="text-sm text-muted">{c.title}</dt>
            <dd className="text-lg font-semibold"><Money cents={c.cents} className={c.tone} /></dd>
            {before.lines > 0 && <dd className="text-xs text-muted">Em {last}: {formatBRL(c.was)}</dd>}
          </div>
        ))}
      </dl>
      <p className="mt-4 border-t border-line pt-3 text-sm">
        {now.pending ? <><strong>{done} de {now.lines}</strong> movimentos já têm categoria. Resolva os pendentes abaixo para completar o mês.</> : "Todos os movimentos do mês estão resolvidos."}
      </p>
      {spent.length > 0 && <p className="mt-1 text-sm text-muted">Maiores saídas: {spent.slice(0, 3).map((s) => `${s.category_name} (${formatBRL(Number(s.total_cents))})`).join(", ")}.</p>}
    </Card>
  );
}
