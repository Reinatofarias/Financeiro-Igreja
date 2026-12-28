import Link from "next/link";

type Item = { href: string; name: string; detail: string; people: number; leader: string; helpers: number; color?: string; note?: string };

export function GroupCards({ items }: { items: Item[] }) {
  return (
    <ul className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
      {items.map((i) => (
        <li key={i.href}>
          <Link href={i.href} className="flex h-full flex-col rounded-xl border border-line bg-surface p-5 transition hover:border-brand/40 hover:shadow-sm">
            <span className="flex items-center gap-2.5 text-base font-semibold tracking-tight">
              {i.color && <span aria-hidden className="h-3 w-3 shrink-0 rounded-full" style={{ background: i.color }} />}
              {i.name}
            </span>
            <span className="mt-1 text-sm text-muted">{i.detail}</span>
            {i.note && <span className="mt-1 text-xs text-muted">{i.note}</span>}
            <span className="mt-auto flex items-baseline justify-between gap-3 pt-4 text-sm">
              <span className={i.leader ? "min-w-0 truncate" : "text-warn"}>{i.leader || "Sem líder"}{i.helpers > 0 && ` + ${i.helpers} ${i.helpers === 1 ? "auxiliar" : "auxiliares"}`}</span>
              <span className="num shrink-0 text-muted">{i.people === 1 ? "1 pessoa" : `${i.people} pessoas`}</span>
            </span>
          </Link>
        </li>
      ))}
    </ul>
  );
}
