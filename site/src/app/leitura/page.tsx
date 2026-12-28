import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { ArteDoDia } from "@/components/arte-do-dia";
import { Icone } from "@/components/icones";
import { LeituraDeHoje, PlanoDeLeitura, TemaDeHoje } from "@/components/leitura";
import { PLANO_ANO } from "@/lib/plano";
import { SITE_URL } from "@/lib/site";

const PDF = `/Plano-de-Leitura-${PLANO_ANO}-Comunidade-Proclamai.pdf`;

export const metadata: Metadata = { title: `Plano de Leitura ${PLANO_ANO}`, description: "A Bíblia inteira em um ano com a Comunidade Proclamai: história e fundamentos, sabedoria e profecia, Jesus e Igreja, dia a dia." };

export default function Leitura() {
  return (
    <>
      <Abertura titulo={`Plano de Leitura ${PLANO_ANO}`} foto="/fotos/adriano.webp" foco="58% 40%"><TemaDeHoje /><LeituraDeHoje /></Abertura>
      <ArteDoDia link={`${SITE_URL}/leitura`} />
      <section className="secao">
        <div className="largura">
          <div className="titulo-linha"><h2>A Bíblia inteira em um ano</h2><a className="botao" href={PDF} download><Icone nome="baixar" /> Baixar o PDF</a></div>
          <PlanoDeLeitura />
        </div>
      </section>
    </>
  );
}
