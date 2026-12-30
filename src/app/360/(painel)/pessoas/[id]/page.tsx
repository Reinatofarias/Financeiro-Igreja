import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { listArks, listSectors, PERSON_COLUMNS, type Person } from "../../data";
import { listPersonReferrals } from "../../setores/data";
import { ReferPerson } from "../../setores/referrals";
import { DeletePersonForm, PersonForm } from "../../forms";
import { Badge, buttonStyles, Card, PageHeader } from "@/components/ui";
import { MoveUnit } from "../../configuracoes/unidades/forms";
import { requireChurch } from "@/lib/auth/church";
import { lessonsLabel, STATUS, type Status } from "@/lib/courses";
import { formatDateBR } from "@/lib/dates";
import { whatsappUrl } from "@/lib/phone";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Pessoa" };

export default async function PessoaPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { id } = await params;
  if (!z.uuid().safeParse(id).success) notFound();
  const supabase = await createClient();
  const [{ data }, inSectors, inArks, sectors, arks, referrals, studies] = await Promise.all([
    supabase.from("people").select(`${PERSON_COLUMNS}, unit_id`).eq("id", id).maybeSingle(),
    supabase.from("sector_people").select("sector_id").eq("person_id", id),
    supabase.from("ark_people").select("ark_id").eq("person_id", id),
    listSectors(me.org.id),
    listArks(me.org.id),
    listPersonReferrals(id),
    supabase.rpc("person_courses", { p_person: id }),
  ]);
  if (!data) notFound();
  const person = data as unknown as Person & { unit_id: string };
  const courses = (studies.data ?? []) as { title: string; program: string | null; status: Status; lessons: number; seen: number }[];
  const groups = [
    ...sectors.filter((s) => inSectors.data?.some((r) => r.sector_id === s.id)).map((s) => ({ href: `/360/setores/${s.slug}`, name: s.name })),
    ...arks.filter((a) => inArks.data?.some((r) => r.ark_id === a.id)).map((a) => ({ href: `/360/arcas/${a.slug}`, name: a.name })),
  ];
  return (
    <>
      <PageHeader
        title={person.full_name}
        description={person.consent_on ? `Cadastro autorizado em ${formatDateBR(person.consent_on)}.` : undefined}
        actions={person.phone && <a href={whatsappUrl(person.phone)} target="_blank" rel="noreferrer" className={buttonStyles.secondary}>Abrir WhatsApp</a>}
      />
      {groups.length > 0 && (
        <p className="flex flex-wrap items-center gap-2 text-sm">
          <span className="text-muted">Participa de</span>
          {groups.map((g) => <Link key={g.href} href={g.href} className="rounded-full border border-line bg-surface px-3 py-1 font-medium hover:border-brand/40">{g.name}</Link>)}
        </p>
      )}
      <Card><PersonForm person={person} isAdmin={me.isAdmin} /></Card>
      {courses.length > 0 && (
        <Card title="Estudos no Ensinai">
          <ul className="divide-y divide-line text-sm">
            {courses.map((c, i) => (
              <li key={i} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2.5">
                <span className="min-w-0 flex-1 basis-40"><span className="block font-medium">{c.title}</span><span className="block text-xs text-muted">{[c.program, `assistiu a ${c.seen} de ${lessonsLabel(c.lessons)}`].filter(Boolean).join(", ")}</span></span>
                <Badge tone={STATUS[c.status].tone}>{STATUS[c.status].label}</Badge>
              </li>
            ))}
          </ul>
        </Card>
      )}
      {referrals && person.is_active && <ReferPerson person={person.id} sectors={sectors.map(({ id, base, name }) => ({ id, base, name }))} referrals={referrals} me={me.userId} timezone={me.org.timezone} />}
      {me.isAdmin && me.units.length > 1 && <Card title="Unidade"><MoveUnit type="pessoa" id={person.id} unit={person.unit_id} units={me.units} /></Card>}
      {me.isAdmin && !person.user_id && <DeletePersonForm id={person.id} />}
    </>
  );
}
