import type { Metadata } from "next";
import Image from "next/image";
import { Abertura } from "@/components/abertura";
import { HISTORIA, HISTORIA_PDF, PRINCIPIOS, QUEM_SOMOS } from "@/lib/conteudo";

export const metadata: Metadata = { title: "Sobre a Comunidade", description: QUEM_SOMOS };

export default function Sobre() {
  return (
    <>
      <Abertura titulo="Sobre a Comunidade"><p>Uma igreja para viver a fé, crescer em comunhão e proclamar o Evangelho de Jesus Cristo.</p></Abertura>
      <section className="secao sobre-quem">
        <div className="largura">
          <div><h2>Quem somos</h2><p className="grande">{QUEM_SOMOS}</p></div>
          <Image src="/fotos/culto.webp" alt="Igreja reunida em pé durante um culto, com o nome Proclamai ao fundo" width={1280} height={630} sizes="(max-width: 900px) 100vw, 55vw" />
        </div>
      </section>
      <section className="secao historia">
        <div className="largura">
          <div className="historia-titulo">
            <h2>Nossa história</h2>
            <a className="botao claro" href={HISTORIA_PDF} target="_blank" rel="noopener noreferrer">Leia a história completa</a>
          </div>
          <ol>{HISTORIA.map((h) => <li key={h.marco}><h3>{h.marco}</h3><p>{h.texto}</p></li>)}</ol>
        </div>
      </section>
      <section className="secao">
        <div className="largura"><h2 className="so-leitor">Missão, visão e valores</h2>
          <dl className="principios">{PRINCIPIOS.map((p) => <div key={p.nome}><dt>{p.nome}</dt><dd>{p.texto}</dd></div>)}</dl>
        </div>
      </section>
    </>
  );
}
