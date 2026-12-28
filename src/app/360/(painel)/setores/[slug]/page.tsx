import { notFound } from "next/navigation";
import { leadership, listLeaders, mySectors } from "../../data";
import { listDutyRoles } from "../../escalas/data";
import { DutyRoles } from "../../escalas/forms";
import { listOwners } from "../../visitantes/data";
import { listSectorReferrals } from "../data";
import { SectorReferrals } from "../referrals";
import { AddPerson } from "../../forms";
import { PeopleList, type ListedPerson } from "../../people-list";
import { ButtonLink, Card, EmptyState, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Setor" };

export default async function SetorPage({ params }: { params: Promise<{ slug: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { slug } = await params;
  const sector = (await mySectors(me)).find((s) => s.slug === slug);
  if (!sector) notFound();
  const supabase = await createClient();
  const [{ data }, leaders, roles, referrals, owners] = await Promise.all([
    supabase.from("sector_people").select("person:people(id, full_name, phone, kind, is_active)").eq("sector_id", sector.id),
    listLeaders(me.org.id),
    listDutyRoles(sector.id),
    listSectorReferrals(sector.id),
    listOwners(me.org.id),
  ]);
  const people = ((data ?? []) as unknown as { person: ListedPerson | null }[]).flatMap((r) => r.person ?? []).sort((a, b) => a.full_name.localeCompare(b.full_name, "pt-BR"));
  const lead = leadership(leaders, sector.id);
  return (
    <>
      <PageHeader title={sector.name} description={lead.text} actions={<>
        {me.isAdmin && <ButtonLink href={`/360/usuarios?setor=${sector.slug}${lead.leader ? "&auxiliar=1" : ""}`} variant="secondary">{lead.leader ? "Adicionar auxiliar" : "Definir líder"}</ButtonLink>}
        {sector.slug === "kids" && <ButtonLink href="/360/kids" variant="secondary">Entrada e saída</ButtonLink>}
        {sector.slug === "ensinai" && <ButtonLink href="/360/ensinai" variant="secondary">Cursos</ButtonLink>}
        {roles && <ButtonLink href={`/360/escalas/nova?setor=${sector.slug}`}>Nova escala</ButtonLink>}
      </>} />
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
        <div className="space-y-5">
          {referrals && referrals.length > 0 && <SectorReferrals referrals={referrals} names={Object.fromEntries(owners.map((o) => [o.user_id, o.full_name]))} me={me.name} timezone={me.org.timezone} />}
          {people.length ? <PeopleList people={people} group={{ sector: sector.id }} /> : <EmptyState title="Ninguém neste setor ainda." />}
        </div>
        <div className="space-y-5">
          <Card title="Adicionar pessoa"><AddPerson sector={sector.id} newHref={`/360/pessoas/nova?setor=${sector.slug}`} /></Card>
          {roles && <div id="funcoes" className="scroll-mt-20"><Card title="Funções da escala"><DutyRoles sector={sector.id} roles={roles.filter((r) => r.is_active)} /></Card></div>}
        </div>
      </div>
    </>
  );
}
