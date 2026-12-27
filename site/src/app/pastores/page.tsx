import type { Metadata } from "next";
import Image from "next/image";
import { Abertura } from "@/components/abertura";
import { PASTORES } from "@/lib/conteudo";

const intro = "Líderes chamados por Deus para servir, cuidar de vidas e conduzir a Comunidade Proclamai segundo os princípios do Reino.";
export const metadata: Metadata = { title: "Nossos Pastores", description: intro };

export default function Pastores() {
  return (
    <>
      <Abertura titulo="Nossos Pastores" foto="/fotos/erika.webp" foco="78% 40%"><p>{intro}</p></Abertura>
      <section className="secao">
        <div className="largura pastores">
          {PASTORES.map((p) => (
            <article key={p.nome}>
              <div className="pastor-foto"><Image src={p.foto} alt={p.nome} width={1080} height={1080} sizes="(max-width: 900px) 92vw, 45vw" style={{ objectPosition: p.foco }} /></div>
              <div><h2>{p.nome}</h2><p className="consagracao">{p.consagracao}</p><p className="grande">{p.texto}</p></div>
            </article>
          ))}
        </div>
      </section>
    </>
  );
}
