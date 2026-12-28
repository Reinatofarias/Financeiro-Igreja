import Link from "next/link";
import { notFound } from "next/navigation";
import { BrandForm, ChurchForm } from "./forms";
import { Card, PageHeader } from "@/components/ui";
import { getContext } from "@/lib/auth/context";
import { requireChurch } from "@/lib/auth/church";
import { getChurchInfo } from "@/lib/church-server";

export const metadata = { title: "Dados da igreja" };

export default async function IgrejaPage() {
  const me = await requireChurch();
  const ctx = me.isAdmin ? await getContext() : null;
  if (!ctx) notFound();
  const church = await getChurchInfo();
  return (
    <>
      <PageHeader title="Dados da igreja" description={<><Link href="/360/configuracoes" className="text-brand underline">Configurações</Link>. Valem no sistema, nos e-mails e nas páginas de inscrição. O site da igreja ainda é atualizado à parte.</>} />
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_22rem]">
        <Card title="Dados e contato"><ChurchForm org={ctx.org} church={church} /></Card>
        <Card title="Logo e cor"><BrandForm key={`${church.logo}${church.color}`} church={church} /></Card>
      </div>
    </>
  );
}
