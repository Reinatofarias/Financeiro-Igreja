import type { Metadata } from "next";
import { VisitorForm } from "./form";
import { ChurchPage } from "@/components/church-page";

export const metadata: Metadata = {
  title: { absolute: "Que bom ter você aqui | Comunidade Proclamai" },
  description: "Conte para a gente que você veio. Leva menos de um minuto.",
};

/** Página do QR code, aberta em comunidadeproclamai.com.br/visitante. */
export default function CadastroPage() {
  return <ChurchPage><VisitorForm /></ChurchPage>;
}
