import { notFound } from "next/navigation";
import { listArks, listSectors } from "../../data";
import { ImportPeople } from "./import-people";
import { ButtonLink, PageHeader } from "@/components/ui";
import { ChooseUnit } from "@/components/unit-picker";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "Importar pessoas" };

export default async function ImportarPessoasPage() {
  const me = await requireChurch();
  if (!me.ready || !me.oversees) notFound();
  const [sectors, arks] = await Promise.all([listSectors(me.org.id), listArks(me.org.id)]);
  return (
    <>
      <PageHeader title="Importar pessoas" description="Traga a lista da igreja de uma planilha. Nada é salvo antes de você conferir." actions={<ButtonLink href="/360/pessoas" variant="secondary">Voltar para Pessoas</ButtonLink>} />
      {me.mustChooseUnit ? <ChooseUnit units={me.units} title="De qual unidade é a planilha?" /> : <ImportPeople sectors={sectors.map(({ id, name }) => ({ id, name }))} arks={arks.map(({ id, name }) => ({ id, name }))} />}
    </>
  );
}
