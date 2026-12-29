import Link from "next/link";
import { notFound } from "next/navigation";
import { UnitActiveForm, UnitForm } from "./forms";
import { Badge, Card, Notice, PageHeader } from "@/components/ui";
import { requireChurch, type PastorRank } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Unidades" };

type Row = { id: string; name: string; kind: string; is_active: boolean };
type Pastor = { unit_id: string | null; pastor_rank: PastorRank; person: { full_name: string } | null };

export default async function UnidadesPage() {
  const me = await requireChurch();
  if (!me.isAdmin) notFound();
  const supabase = await createClient({ wholeChurch: true });
  const count = (table: "people" | "arks" | "sectors", unit: string) => supabase.from(table).select("id", { count: "exact", head: true }).eq("unit_id", unit).eq("is_active", true).then((r) => r.count ?? 0);
  const [units, pastors] = await Promise.all([
    supabase.from("units").select("id, name, kind, is_active").eq("organization_id", me.org.id).order("kind", { ascending: false }).order("created_at"),
    supabase.from("access_grants").select("unit_id, pastor_rank, person:people(full_name)").eq("organization_id", me.org.id).eq("level", "pastor").is("revoked_at", null).order("created_at"),
  ]);
  const rows = await Promise.all(((units.data ?? []) as Row[]).map(async (u) => ({ ...u, counts: await Promise.all([count("people", u.id), count("arks", u.id), count("sectors", u.id)]) })));
  const names = (rank: PastorRank, unit: string | null) => ((pastors.data ?? []) as unknown as Pastor[]).filter((p) => p.pastor_rank === rank && p.unit_id === unit).map((p) => p.person?.full_name).filter(Boolean).join(", ");
  const president = names("presidente", null);
  const many = (n: number, one: string, more: string) => `${n} ${n === 1 ? one : more}`;
  return (
    <>
      <PageHeader title="Unidades" description={<><Link href="/360/configuracoes" className="text-brand underline">Configurações</Link>. A sede e as congregações da igreja, cada uma com as suas pessoas, arcas, setores, escalas, visitantes, eventos e Kids.</>} />
      <Notice>{president ? `Pastor(a) presidente: ${president}. Vê todas as unidades.` : "Ainda não há pastor(a) presidente no sistema."} Para escolher os pastores, vá em <Link href="/360/usuarios" className="font-medium underline">Usuários</Link>.</Notice>
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
        <ul className="space-y-3">
          {rows.map((u) => (
            <li key={u.id}>
              <Card title={u.name} actions={u.is_active ? u.kind === "sede" && <Badge tone="info">Sede</Badge> : <Badge>Desativada</Badge>}>
                <p className="text-sm">{[many(u.counts[0], "pessoa", "pessoas"), many(u.counts[1], "arca", "arcas"), many(u.counts[2], "setor", "setores")].join(", ")}.</p>
                <p className="mt-1 text-sm text-muted">Pastor(a) local: {names("local", u.id) || "ainda não definido"}.{names("auxiliar", u.id) && ` Auxiliares: ${names("auxiliar", u.id)}.`}</p>
                <details className="mt-3 border-t border-line pt-3">
                  <summary className="cursor-pointer text-sm font-medium text-brand">Alterar</summary>
                  <div className="mt-3 space-y-3"><UnitForm unit={u} />{u.kind !== "sede" && <UnitActiveForm id={u.id} name={u.name} active={u.is_active} />}</div>
                </details>
              </Card>
            </li>
          ))}
        </ul>
        <Card title="Nova unidade"><UnitForm /></Card>
      </div>
    </>
  );
}
