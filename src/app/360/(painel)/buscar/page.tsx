import Link from "next/link";
import { buttonStyles, EmptyState, Input, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { formatDateBR, formatDateTimeBR } from "@/lib/dates";
import { formatPhone } from "@/lib/phone";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Buscar" };

type Kind = "pessoa" | "setor" | "arca" | "evento" | "escala" | "curso" | "lancamento";
type Hit = { kind: Kind; ref: string; title: string; detail: string | null };
const GROUPS: { kind: Kind; label: string; href: string }[] = [
  { kind: "pessoa", label: "Pessoas", href: "/360/pessoas/" },
  { kind: "arca", label: "Arcas", href: "/360/arcas/" },
  { kind: "setor", label: "Setores", href: "/360/setores/" },
  { kind: "escala", label: "Escalas", href: "/360/escalas/" },
  { kind: "evento", label: "Eventos", href: "/360/eventos/" },
  { kind: "curso", label: "Ensinai", href: "/360/ensinai/" },
  { kind: "lancamento", label: "Lançamentos do financeiro", href: "/financeiro/lancamentos/" },
];

export default async function BuscarPage({ searchParams }: { searchParams: Promise<{ q?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const q = String((await searchParams).q ?? "").trim().slice(0, 60);
  const { data, error } = q.length > 1 ? await (await createClient()).rpc("search_all", { p_org: me.org.id, p_q: q }) : { data: [], error: null };
  const hits = (data ?? []) as Hit[];
  const detail = (h: Hit) => {
    if (!h.detail) return "";
    if (h.kind === "pessoa") return h.detail.includes("@") ? h.detail : formatPhone(h.detail);
    if (h.kind === "evento") return formatDateTimeBR(h.detail, me.org.timezone);
    return h.kind === "arca" ? h.detail : formatDateBR(h.detail);
  };
  return (
    <>
      <PageHeader title="Buscar" description="Procure em tudo o que você pode ver no sistema." />
      <form className="flex gap-2" role="search">
        <Input key={q} name="q" type="search" defaultValue={q} autoFocus={!q} placeholder="Nome, telefone, arca, evento…" aria-label="O que você procura" />
        <button className={buttonStyles.primary}>Buscar</button>
      </form>
      {error ? <EmptyState title="Não foi possível buscar agora. Tente de novo em instantes." />
        : q.length === 1 ? <p className="text-sm text-muted">Escreva pelo menos duas letras.</p>
        : q && !hits.length ? <EmptyState title={`Nada encontrado para “${q}”.`}>Tente só uma parte do nome.</EmptyState>
        : GROUPS.filter((g) => hits.some((h) => h.kind === g.kind)).map((g) => (
          <section key={g.kind} className="space-y-2">
            <h2 className="text-[15px] font-semibold tracking-tight">{g.label}</h2>
            <ul className="divide-y divide-line overflow-hidden rounded-xl border border-line bg-surface">
              {hits.filter((h) => h.kind === g.kind).map((h) => (
                <li key={h.ref}><Link href={g.href + h.ref} className="flex items-center justify-between gap-3 px-4 py-3.5 transition hover:bg-bg"><span className="min-w-0 truncate font-medium">{h.title}</span><span className="shrink-0 text-xs text-muted">{detail(h)}</span></Link></li>
              ))}
            </ul>
          </section>
        ))}
    </>
  );
}
