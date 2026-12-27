import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { LeituraDeHoje, PlanoDeLeitura } from "@/components/leitura";
import { PLANO_ANO } from "@/lib/plano";

export const metadata: Metadata = { title: `Plano de Leitura ${PLANO_ANO}`, description: "A Bíblia em um ano com a Comunidade Proclamai: Antigo Testamento, Novo Testamento e Sabedoria, dia a dia." };

export default function Leitura() {
  return (
    <>
      <Abertura titulo={`Plano de Leitura ${PLANO_ANO}`} foto="/fotos/adriano.webp" foco="58% 40%"><p>“Lâmpada para os meus pés é tua palavra.”</p><LeituraDeHoje /></Abertura>
      <section className="secao"><div className="largura"><PlanoDeLeitura /></div></section>
    </>
  );
}
