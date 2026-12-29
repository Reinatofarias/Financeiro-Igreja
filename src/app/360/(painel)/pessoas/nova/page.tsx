import { notFound } from "next/navigation";
import { myArks, mySectors } from "../../data";
import { PersonForm } from "../../forms";
import { Card, PageHeader } from "@/components/ui";
import { ChooseUnit } from "@/components/unit-picker";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Cadastrar pessoa" };

export default async function NovaPessoaPage({ searchParams }: { searchParams: Promise<{ setor?: string; arca?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { setor, arca } = await searchParams;
  const sector = setor ? (await mySectors(me)).find((s) => s.slug === setor) : undefined;
  const ark = !sector && arca ? (await myArks(me)).find((a) => a.slug === arca) : undefined;
  const group = sector ?? ark;
  if (!group && !me.oversees) notFound();
  const back = sector ? `/360/setores/${sector.slug}` : ark ? `/360/arcas/${ark.slug}` : undefined;
  return (
    <>
      <PageHeader title="Cadastrar pessoa" description={group ? `A pessoa já entra em ${group.name}.` : undefined} />
      {!group && me.mustChooseUnit ? <ChooseUnit units={me.units} /> : <Card><PersonForm isAdmin={me.isAdmin} sector={sector?.id} ark={ark?.id} back={back} /></Card>}
    </>
  );
}
