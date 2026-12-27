import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { ChaveCopiavel } from "@/components/copiar";
import { PIX_IGREJA, PIX_PROJETOS } from "@/lib/conteudo";

const intro = "Sua generosidade fortalece a obra de Deus, sustenta a igreja e amplia o alcance dos projetos que transformam vidas.";
export const metadata: Metadata = { title: "Contribuições", description: intro };

export default function Contribuicoes() {
  return (
    <>
      <Abertura titulo="Contribuições" foto="/fotos/servir.webp" foco="50% 50%"><p>{intro}</p></Abertura>
      <section className="secao">
        <div className="largura contribuir">
          <div>
            <h2>Para a igreja</h2>
            <p>As contribuições são utilizadas para manutenção da igreja, ações ministeriais, apoio pastoral e expansão do Reino de Deus.</p>
          </div>
          <div className="chaves destaque">{PIX_IGREJA.map((p) => <ChaveCopiavel key={p.chave} {...p} />)}</div>
          <div>
            <h2>Para os projetos</h2>
            <p>Você também pode contribuir diretamente com os projetos vinculados à Comunidade Proclamai.</p>
          </div>
          <div className="chaves">{PIX_PROJETOS.map((p) => <div key={p.nome}><h3>{p.nome}</h3><ChaveCopiavel tipo={p.tipo} chave={p.chave} /></div>)}</div>
        </div>
      </section>
      <section className="versiculo">
        <blockquote className="largura">
          <p>“Cada um contribua segundo propôs no coração, não com tristeza ou por necessidade; porque Deus ama ao que dá com alegria.”</p>
          <cite>2 Coríntios 9:7</cite>
        </blockquote>
      </section>
    </>
  );
}
