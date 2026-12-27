import Link from "next/link";
import type { RosterSummary } from "./data";
import { Badge } from "@/components/ui";
import { longDate } from "@/lib/dates";

export function RosterList({ rosters, sectorName }: { rosters: RosterSummary[]; sectorName: (id: string) => string | undefined }) {
  return (
    <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
      {rosters.map((r) => {
        const count = (s: string) => r.people.filter((p) => p.status === s).length;
        const [no, waiting] = [count("recusado"), count("pendente")];
        return (
          <li key={r.id}>
            <Link href={`/360/escalas/${r.id}`} className="flex items-center gap-4 px-4 py-3.5 transition hover:bg-bg">
              <span aria-hidden className="w-11 shrink-0 text-center leading-none">
                <span className="num block text-xl font-semibold">{r.on_date.slice(8)}</span>
                <span className="mt-1 block text-xs text-muted">{longDate(r.on_date).slice(0, 3)}</span>
              </span>
              <span className="min-w-0 flex-1">
                <span className="block truncate font-medium">{r.title}</span>
                <span className="block truncate text-xs text-muted">
                  {[sectorName(r.sector_id), `${longDate(r.on_date)}, ${r.starts_at.slice(0, 5)}`].filter(Boolean).join(" · ")}
                </span>
              </span>
              {!r.people.length ? <Badge tone="warn">Vazia</Badge> : no ? <Badge tone="bad">{no} não {no === 1 ? "pode" : "podem"}</Badge> : waiting ? <Badge tone="warn">{waiting} sem resposta</Badge> : <Badge tone="good">Completa</Badge>}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}
