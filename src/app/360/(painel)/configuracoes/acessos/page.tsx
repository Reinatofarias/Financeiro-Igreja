import Link from "next/link";
import { notFound } from "next/navigation";
import { listArks, listSectors } from "../../data";
import { Card, PageHeader } from "@/components/ui";
import { LEVEL_LABEL, PASTOR_LABEL, requireChurch, type Grant, type GrantLevel, type PastorRank } from "@/lib/auth/church";
import { ROLE_LABEL, type Role } from "@/lib/auth/context";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Quem vê o quê" };

type GrantRow = Grant & { is_helper: boolean; person: { full_name: string } | null };

const LEVELS: { level: GrantLevel; rank?: PastorRank; sees: string[]; not: string }[] = [
  { level: "pastor", rank: "presidente", sees: ["Todas as unidades, juntas ou uma de cada vez", "Todas as pessoas, arcas e setores", "Escalas, visitantes, eventos, Kids, cursos e pedidos de oração"], not: "Para criar usuários e abrir o financeiro, precisa ser também administrador." },
  { level: "pastor", rank: "local", sees: ["Todas as pessoas, arcas e setores da unidade dele", "Escalas, visitantes, eventos, Kids e pedidos de oração da unidade", "O relatório do mês da unidade"], not: "Não vê as outras unidades, os usuários nem o financeiro." },
  { level: "pastor", rank: "auxiliar", sees: ["O mesmo que o pastor local da unidade dele"], not: "Cadastra e acompanha, mas não exclui." },
  { level: "supervisor_arcas", sees: ["As arcas, com encontros e presença, de uma unidade ou de todas", "As pessoas das arcas", "Pedidos de oração das arcas"], not: "Não vê os setores nem as escalas." },
  { level: "lider_arca", sees: ["A própria arca, com encontros e presença", "As pessoas e os visitantes da arca", "Pedidos de oração da arca"], not: "Não vê as outras arcas." },
  { level: "lider_setor", sees: ["O próprio setor e as pessoas dele", "As escalas do setor", "Quem foi encaminhado para o setor"], not: "Não vê os outros setores. Consolidação também cuida dos visitantes, Kids da entrada das crianças e Ensinai dos cursos." },
];
const FINANCE: { role: Role; sees: string }[] = [
  { role: "tesoureiro", sees: "Lança, estorna, cuida dos cadastros e dos doadores e fecha o mês." },
  { role: "operador", sees: "Lança entradas, saídas e transferências e opera o caixa." },
  { role: "aprovador", sees: "Confere caixas e aprova ou recusa despesas." },
  { role: "auditor", sees: "Lê tudo do financeiro, inclusive doadores e auditoria, sem alterar." },
  { role: "lideranca", sees: "Vê o resumo e os relatórios, sem o nome dos doadores." },
];

function People({ names }: { names: string[] }) {
  return names.length ? <p className="text-sm">{names.join(", ")}</p> : <p className="text-sm text-muted">Ninguém por enquanto.</p>;
}

export default async function AcessosPage() {
  const me = await requireChurch();
  if (!me.isAdmin) notFound();
  const supabase = await createClient({ wholeChurch: true });
  const [sectors, arks, grants, members, profiles] = await Promise.all([
    listSectors(me.org.id, true),
    listArks(me.org.id, true),
    supabase.from("access_grants").select("level, pastor_rank, unit_id, sector_id, ark_id, is_helper, person:people(full_name)").eq("organization_id", me.org.id).is("revoked_at", null).order("created_at"),
    supabase.from("memberships").select("user_id, role").eq("organization_id", me.org.id).eq("is_active", true).order("created_at"),
    supabase.from("profiles").select("id, full_name, email"),
  ]);
  const rows = (grants.data ?? []) as unknown as GrantRow[];
  const place = (g: GrantRow) => [sectors.find((s) => s.id === g.sector_id)?.name ?? arks.find((a) => a.id === g.ark_id)?.name ?? (me.units.length > 1 ? me.units.find((u) => u.id === g.unit_id)?.name : undefined), g.is_helper && "auxiliar"].filter(Boolean).join(", ");
  const who = (level: GrantLevel, rank?: PastorRank) => rows.filter((g) => g.level === level && (!rank || g.pastor_rank === rank)).map((g) => `${g.person?.full_name ?? "Sem nome"}${place(g) ? ` (${place(g)})` : ""}`);
  const inRole = (role: Role) => (members.data ?? []).filter((m) => m.role === role).map((m) => { const p = profiles.data?.find((x) => x.id === m.user_id); return p?.full_name || p?.email || "Sem nome"; });
  return (
    <>
      <PageHeader title="Quem vê o quê" description={<><Link href="/360/configuracoes" className="text-brand underline">Configurações</Link>. Cada pessoa abre só o que o nível dela permite. Para mudar o nível de alguém, vá em <Link href="/360/usuarios" className="text-brand underline">Usuários</Link>.</>} />
      <div className="grid gap-4 md:grid-cols-2">
        <Card title="Administrador" className="md:col-span-2">
          <p className="text-sm text-muted">Vê e altera tudo, inclusive usuários, configurações e financeiro. A verificação em duas etapas é obrigatória.</p>
          <div className="mt-3"><People names={inRole("admin")} /></div>
        </Card>
        {LEVELS.map((l) => (
          <Card key={l.level + (l.rank ?? "")} title={l.rank ? PASTOR_LABEL[l.rank] : l.level === "lider_arca" || l.level === "lider_setor" ? `${LEVEL_LABEL[l.level]} e auxiliares` : LEVEL_LABEL[l.level]}>
            <ul className="list-disc space-y-1 pl-5 text-sm">{l.sees.map((s) => <li key={s}>{s}</li>)}</ul>
            <p className="mt-2 text-sm text-muted">{l.not}</p>
            <div className="mt-3 border-t border-line pt-3"><People names={who(l.level, l.rank)} /></div>
          </Card>
        ))}
        <Card title="Financeiro" className="md:col-span-2">
          <p className="mb-3 text-sm text-muted">Quem é só do financeiro não vê pessoas, arcas nem setores.</p>
          <dl className="divide-y divide-line">
            {FINANCE.map((f) => (
              <div key={f.role} className="grid gap-1 py-3 first:pt-0 last:pb-0 sm:grid-cols-[12rem_minmax(0,1fr)_minmax(0,1fr)] sm:gap-4">
                <dt className="text-sm font-medium">{ROLE_LABEL[f.role]}</dt>
                <dd className="text-sm text-muted">{f.sees}</dd>
                <dd><People names={inRole(f.role)} /></dd>
              </div>
            ))}
          </dl>
        </Card>
      </div>
    </>
  );
}
