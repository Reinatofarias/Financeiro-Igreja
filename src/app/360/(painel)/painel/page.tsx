import Link from "next/link";
import { Care } from "./care";
import { NextSteps } from "./next-steps";
import { countPeople, listLeaders, meetingLabel, myArks, mySectors } from "../data";
import { countOpenPrayers } from "../arcas/data";
import { listRosters } from "../escalas/data";
import { countWaiting } from "../setores/data";
import { RosterList } from "../escalas/roster-list";
import { InstallTip } from "@/components/install-tip";
import { ButtonLink, Card, PageHeader, Stat } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { todayIn } from "@/lib/dates";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Início" };

export default async function PainelPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  const supabase = await createClient();
  const [sectors, arks, leaders, people] = await Promise.all([
    mySectors(me),
    myArks(me),
    listLeaders(me.org.id),
    supabase.from("people").select("id", { count: "exact", head: true }).eq("organization_id", me.org.id).eq("is_active", true),
  ]);
  const [bySector, byArk, rosters, prayers, waiting] = await Promise.all([
    countPeople("sector_people", sectors.map((s) => s.id)), countPeople("ark_people", arks.map((a) => a.id)),
    listRosters(sectors.map((s) => s.id), todayIn(me.org.timezone)),
    countOpenPrayers(me.org.id),
    countWaiting(sectors.map((s) => s.id)),
  ]);
  const missing = me.oversees
    ? sectors.filter((s) => !leaders.some((l) => l.sector_id === s.id && !l.is_helper))
    : [];
  const supervises = me.oversees || me.grants.some((g) => g.level === "supervisor_arcas");
  return (
    <>
      <PageHeader title={`Olá, ${me.name.split(/[\s@]/)[0]}`} description={me.oversees ? "A igreja inteira em um só lugar." : "O que você cuida na igreja."} />
      {!me.oversees && <NextSteps me={me} arks={supervises ? arks.filter((a) => me.grants.some((g) => g.ark_id === a.id)) : arks} sectors={sectors} people={bySector} waiting={waiting} rosters={rosters} />}
      <InstallTip />
      {me.oversees && (
        <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
          <Stat label="Pessoas" value={people.count ?? 0} href="/360/pessoas" featured />
          <Stat label="Setores" value={sectors.length} href="/360/setores" />
          <Stat label="Arcas" value={arks.length} href="/360/arcas" />
          <Stat label="Líderes" value={new Set(leaders.map((l) => l.person_id)).size} href={me.isAdmin ? "/360/usuarios" : undefined} />
        </div>
      )}
      {supervises && <Care me={me} arks={arks} leaders={leaders} prayers={prayers} />}
      {me.oversees && waiting.size > 0 && (
        <Card title="Esperando atendimento nos setores">
          <ul className="flex flex-wrap gap-2">
            {sectors.filter((s) => waiting.has(s.id)).map((s) => (
              <li key={s.id}><Link href={`/360/setores/${s.slug}`} className="block rounded-full border border-line px-3 py-1.5 text-sm font-medium hover:border-brand/40">{s.name}: {waiting.get(s.id)}</Link></li>
            ))}
          </ul>
        </Card>
      )}
      {rosters && rosters.length > 0 && (
        <section className="space-y-3">
          <div className="flex items-center justify-between gap-3">
            <h2 className="text-[15px] font-semibold tracking-tight">Próximas escalas</h2>
            <ButtonLink variant="ghost" href="/360/escalas">Ver todas</ButtonLink>
          </div>
          <RosterList rosters={rosters.slice(0, 5)} sectorName={(id) => (sectors.length > 1 ? sectors.find((s) => s.id === id)?.name : undefined)} />
        </section>
      )}
      {missing.length > 0 && (
        <Card title={`${missing.length} ${missing.length === 1 ? "setor ainda sem líder" : "setores ainda sem líder"}`} actions={me.isAdmin && <ButtonLink href="/360/usuarios">Criar usuário</ButtonLink>}>
          <p className="text-sm text-muted">{missing.map((m) => m.name).join(", ")}.</p>
        </Card>
      )}
      {!me.oversees && (
        <div className="grid gap-3 sm:grid-cols-2">
          {sectors.map((s) => <GroupLink key={s.id} href={`/360/setores/${s.slug}`} kind="Setor" name={s.name} detail={[peopleLabel(bySector.get(s.id)), waitingLabel(waiting.get(s.id))].filter(Boolean).join(" · ")} />)}
          {/* Quem acompanha todas já viu as arcas no cartão de cuidado. */}
          {!supervises && arks.map((a) => <GroupLink key={a.id} href={`/360/arcas/${a.slug}`} kind="Arca" name={a.name} detail={[peopleLabel(byArk.get(a.id)), meetingLabel(a), prayerLabel(prayers.get(a.id))].filter(Boolean).join(" · ")} color={a.color} />)}
        </div>
      )}
    </>
  );
}

const peopleLabel = (n = 0) => (n === 1 ? "1 pessoa" : `${n} pessoas`);
const waitingLabel = (n = 0) => (n ? `${n} esperando atendimento` : "");
const prayerLabel = (n = 0) => (n ? `${n} ${n === 1 ? "pedido de oração" : "pedidos de oração"}` : "");

function GroupLink({ href, kind, name, detail, color }: { href: string; kind: string; name: string; detail: string; color?: string }) {
  return (
    <Link href={href} className="block rounded-xl border border-line bg-surface p-5 transition hover:border-brand/40 hover:shadow-sm">
      <p className="flex items-center gap-2 text-xs font-medium text-muted">
        {color && <span aria-hidden className="h-2.5 w-2.5 rounded-full" style={{ background: color }} />}
        {kind}
      </p>
      <p className="mt-1 text-lg font-semibold tracking-tight">{name}</p>
      <p className="mt-1 text-sm text-muted">{detail}</p>
    </Link>
  );
}
