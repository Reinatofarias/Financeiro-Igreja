import Link from "next/link";
import { RemoveButton } from "./forms";
import { KIND_LABEL, type Person } from "./data";
import { Badge } from "@/components/ui";
import { formatPhone, whatsappUrl } from "@/lib/phone";

export type ListedPerson = Pick<Person, "id" | "full_name" | "phone" | "kind" | "is_active">;

export function PeopleList({ people, group }: { people: ListedPerson[]; group?: { sector?: string; ark?: string } }) {
  return (
    <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
      {people.map((p) => (
        <li key={p.id} className="flex items-center gap-3 px-4 py-3.5">
          <span aria-hidden className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-brand-soft text-xs font-semibold text-brand">
            {p.full_name.split(/\s+/).slice(0, 2).map((w) => w[0]?.toUpperCase()).join("")}
          </span>
          <div className="min-w-0 flex-1">
            <Link href={`/360/pessoas/${p.id}`} className="-my-2 block truncate py-2 font-medium hover:text-brand hover:underline">{p.full_name}</Link>
            <p className="text-xs text-muted">{p.phone && <><span className="num">{formatPhone(p.phone)}</span> · </>}{KIND_LABEL[p.kind]}</p>
          </div>
          {!p.is_active && <Badge>Inativo</Badge>}
          {p.phone && (
            <a href={whatsappUrl(p.phone)} target="_blank" rel="noreferrer" aria-label={`WhatsApp de ${p.full_name}`} className="inline-flex min-h-10 items-center rounded-lg px-2 text-sm sm:px-3 font-medium text-brand hover:bg-brand-soft">
              WhatsApp
            </a>
          )}
          {group && <RemoveButton person={p.id} name={p.full_name} {...group} />}
        </li>
      ))}
    </ul>
  );
}
