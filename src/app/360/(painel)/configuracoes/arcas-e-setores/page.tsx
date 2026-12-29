import Link from "next/link";
import { notFound } from "next/navigation";
import { leadership, listLeaders } from "../../data";
import { GroupActiveForm, GroupForm, type Group, type GroupType } from "../forms";
import { MoveUnit } from "../unidades/forms";
import { ChooseUnit } from "@/components/unit-picker";
import { DeleteItem } from "@/components/delete-item";
import { Card, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Arcas e setores" };

type Row = Group & { unit_id: string; slug: string; is_active: boolean };

export default async function ArcasESetoresPage() {
  const me = await requireChurch();
  if (!me.isAdmin) notFound();
  const many = me.units.length > 1;
  const supabase = await createClient();
  const [arks, sectors, leaders] = await Promise.all([
    supabase.from("arks").select("id, slug, unit_id, name, color, for_leaders, is_active").eq("organization_id", me.org.id).order("sort"),
    supabase.from("sectors").select("id, slug, unit_id, name, description, is_active").eq("organization_id", me.org.id).order("sort"),
    listLeaders(me.org.id),
  ]);

  const list = (type: GroupType, rows: Row[]) => (
    <ul className="divide-y divide-line">
      {rows.filter((r) => r.is_active).map((r) => (
        <li key={r.id}>
          <details className="group">
            <summary className="flex min-h-14 cursor-pointer list-none items-center gap-3 py-2 [&::-webkit-details-marker]:hidden">
              {r.color && <span aria-hidden className="h-3 w-3 shrink-0 rounded-full" style={{ background: r.color }} />}
              <span className="min-w-0 flex-1">
                <span className="block truncate font-medium">{r.name}</span>
                <span className="block truncate text-xs text-muted">{many && !me.unit && `${me.units.find((u) => u.id === r.unit_id)?.name}. `}{leadership(leaders, r.id).text}</span>
              </span>
              <span className="text-sm font-medium text-brand group-open:hidden">Alterar</span>
              <span className="hidden text-sm font-medium text-brand group-open:inline">Fechar</span>
            </summary>
            <div className="space-y-4 pb-5 pt-2">
              <GroupForm type={type} group={r} />
              {many && <div className="border-t border-line pt-3"><MoveUnit type={type} id={r.id} unit={r.unit_id} units={me.units} /></div>}
              <div className="flex flex-wrap items-start gap-x-4 gap-y-2 border-t border-line pt-3">
                <Link href={`/360/usuarios?${type}=${r.slug}${leadership(leaders, r.id).leader ? "&auxiliar=1" : ""}`} className="inline-flex min-h-10 items-center text-sm font-medium text-brand underline">{leadership(leaders, r.id).leader ? "Adicionar auxiliar" : "Definir líder"}</Link>
                <GroupActiveForm type={type} id={r.id} name={r.name} active />
              </div>
            </div>
          </details>
        </li>
      ))}
    </ul>
  );
  const inactive = (type: GroupType, rows: Row[]) => {
    const off = rows.filter((r) => !r.is_active);
    if (!off.length) return null;
    return (
      <div className="mt-5 border-t border-line pt-4">
        <h3 className="text-sm font-medium text-muted">Desativados</h3>
        <ul className="mt-2 space-y-2">
          {off.map((r) => <li key={r.id} className="flex items-center justify-between gap-3"><span className="min-w-0 truncate text-sm">{r.name}</span><span className="flex shrink-0 flex-wrap justify-end gap-2"><GroupActiveForm type={type} id={r.id} name={r.name} active={false} /><DeleteItem type={type} id={r.id} name={r.name} confirm={type === "arca" ? `Excluir ${r.name} de vez? Os encontros, as presenças e os pedidos de oração dela também são apagados. As pessoas continuam no cadastro. Não dá para desfazer.` : `Excluir ${r.name} de vez? As escalas e os encaminhamentos dele também são apagados. As pessoas continuam no cadastro. Não dá para desfazer.`} /></span></li>)}
        </ul>
      </div>
    );
  };
  const section = (type: GroupType, title: string, add: string, rows: Row[]) => (
    <Card title={title}>
      {list(type, rows)}
      <details className="mt-4 rounded-lg border border-line p-4">
        <summary className="cursor-pointer text-sm font-medium text-brand">{add}</summary>
        <div className="mt-4">{me.mustChooseUnit ? <ChooseUnit units={me.units} /> : <GroupForm type={type} />}</div>
      </details>
      {inactive(type, rows)}
    </Card>
  );
  return (
    <>
      <PageHeader title="Arcas e setores" description={<><Link href="/360/configuracoes" className="text-brand underline">Configurações</Link>. As mudanças valem no sistema. O site da igreja ainda é atualizado à parte.</>} />
      <div className="grid grid-cols-1 items-start gap-5 xl:grid-cols-2">
        {section("arca", "Arcas", "Criar uma arca", (arks.data ?? []) as Row[])}
        {section("setor", "Setores", "Criar um setor", (sectors.data ?? []) as Row[])}
      </div>
    </>
  );
}
