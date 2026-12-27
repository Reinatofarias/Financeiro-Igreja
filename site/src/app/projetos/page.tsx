import type { Metadata } from "next";
import Image from "next/image";
import { Abertura } from "@/components/abertura";
import { BotaoRadio } from "@/components/radio";
import { ViraCarta } from "@/components/vira-carta";
import { PROJETOS } from "@/lib/conteudo";

export const metadata: Metadata = { title: "Nossos Projetos", description: "Rádio Proclamai, CTEP e Instituto Compaixão: os projetos da Comunidade Proclamai." };

export default function Projetos() {
  return (
    <>
      <Abertura titulo="Nossos Projetos"><p>A rádio, o centro de treinamento e o braço social da nossa comunidade.</p><BotaoRadio className="botao claro" /></Abertura>
      <section className="secao">
        <div className="largura cartas tres">
          {PROJETOS.map((p) => (
            <ViraCarta key={p.id} nome={p.nome} frente={<Image className="logo-projeto" src={`/projetos/${p.id}.webp`} alt="" width={640} height={400} sizes="240px" />}>
              <p>{p.texto}</p>
              <div className="carta-acoes"><a href={p.url} target="_blank" rel="noopener noreferrer">{p.acao}</a></div>
            </ViraCarta>
          ))}
        </div>
      </section>
    </>
  );
}
