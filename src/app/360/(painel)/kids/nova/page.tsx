import { notFound } from "next/navigation";
import { servesKids } from "../data";
import { KidForm } from "../forms";
import { Card, PageHeader } from "@/components/ui";
import { ChooseUnit } from "@/components/unit-picker";
import { requireChurch } from "@/lib/auth/church";
import { todayIn } from "@/lib/dates";

export const metadata = { title: "Cadastrar criança" };

export default async function NovaCriancaPage() {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!(await servesKids(me))) notFound();
  return (
    <>
      <PageHeader title="Cadastrar criança" description="Só na primeira vez. Depois, basta procurar pelo nome." />
      {me.mustChooseUnit ? <ChooseUnit units={me.units} /> : <Card><KidForm today={todayIn(me.org.timezone)} /></Card>}
    </>
  );
}
