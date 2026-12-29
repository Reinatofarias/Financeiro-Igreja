import { churchTitle } from "@/lib/church-server";
import type { Metadata } from "next";
import { VisitorForm } from "./form";
import { createAdminClient } from "@/lib/supabase/admin";
import { ChurchPage } from "@/components/church-page";

// O nome da igreja vem do banco a cada visita.
export const dynamic = "force-dynamic";

export const generateMetadata = async (): Promise<Metadata> => ({
  title: await churchTitle("Que bom ter você aqui"),
  description: "Conte para a gente que você veio. Leva menos de um minuto.",
});

/** Página do QR code, aberta em /visitante no site da igreja. */
export default async function CadastroPage() {
  const { data } = await createAdminClient().rpc("public_units");
  return <ChurchPage><VisitorForm units={(data ?? []) as { id: string; name: string }[]} /></ChurchPage>;
}
