import Image from "next/image";
import Link from "next/link";
import { Anel } from "@/components/anel";
import { ExploradorDeSetores } from "@/components/explorador";
import { FotosNoSimbolo } from "@/components/hero";
import { LeituraDeHoje, TemaDeHoje } from "@/components/leitura";
import { Videos } from "@/components/videos";
import { ListaDeCultos } from "@/components/lista-de-cultos";
import { ARCAS, IGREJA, PASTORES, PROJETOS, QUEM_SOMOS, ROTA_IGREJA, VISITA } from "@/lib/conteudo";
import { buscarMensagens } from "@/lib/ministracoes";

export const revalidate = 3600;

export default async function Inicio() {
  const mensagens = (await buscarMensagens()).slice(0, 3);
  return (
    <>
      <section className="hero">
        <div className="largura">
          <div className="hero-texto">
            <h1>Comunidade Proclamai</h1>
            <p className="hero-sub">{IGREJA.subtitulo}</p>
            <div className="acoes">
              <Link className="botao claro" href={VISITA.href}>{VISITA.nome}</Link>
              <Link className="botao contorno" href="/sobre">Conheça a Comunidade</Link>
            </div>
          </div>
          <FotosNoSimbolo />
        </div>
      </section>

      <section className="cultos" aria-labelledby="t-cultos">
        <div className="largura">
          <h2 id="t-cultos">Venha estar com a gente</h2>
          <ListaDeCultos />
          <div className="cultos-onde">
            <p>{IGREJA.endereco}<br />{IGREJA.bairro}</p>
            <a className="botao" href={ROTA_IGREJA} target="_blank" rel="noopener noreferrer">Como chegar</a>
            <Link className="elo" href="/eventos">Veja nossa programação</Link>
          </div>
        </div>
      </section>

      {/* A foto começa dentro do símbolo da igreja e se abre até ocupar a tela conforme a página rola. */}
      <section className="manifesto">
        <div className="manifesto-cena">
          <div className="manifesto-foto">
            <Image className="larga" src="/fotos/culto.webp" alt="Igreja reunida em pé durante um culto, com o nome Proclamai ao fundo" fill sizes="100vw" />
            <Image className="alta" src="/fotos/culto-circulo.webp" alt="Igreja reunida em pé durante um culto, com o nome Proclamai ao fundo" fill sizes="100vh" />
          </div>
          <Anel />
          <div className="largura manifesto-texto">
            <h2>Quem somos</h2>
            <p>{QUEM_SOMOS}</p>
            <Link className="botao claro" href="/sobre">Conheça nossa história</Link>
          </div>
        </div>
      </section>

      {mensagens.length > 0 && (
        <section className="mensagens-inicio">
          <div className="largura">
            <div className="titulo-linha"><h2>Últimas ministrações</h2><Link className="elo" href="/ministracoes">Ver todas</Link></div>
            <Videos videos={mensagens} />
          </div>
        </section>
      )}

      <section className="mural">
        <div className="largura">
          <h2>Doze setores, um só corpo</h2>
          <ExploradorDeSetores />
        </div>
      </section>

      <section className="pastores-inicio">
        <div className="largura">
          <div className="titulo-linha"><h2>Nossos pastores</h2><Link className="elo" href="/pastores">Conheça cada um</Link></div>
          <ul>
            {PASTORES.map((p) => (
              <li key={p.nome}><Link href="/pastores"><Image src={p.foto} alt="" fill sizes="(max-width: 760px) 80vw, 45vw" style={{ objectPosition: p.foco }} /><span><strong>{p.nome}</strong>{p.consagracao}</span></Link></li>
            ))}
          </ul>
        </div>
      </section>

      <section className="arcas-inicio">
        <div className="largura">
          <div>
            <h2>Arcas</h2>
            <p>Conheça os grupos de relacionamento da nossa comunidade.</p>
            <Link className="botao" href="/arcas">Encontre uma arca</Link>
          </div>
          <ul>{ARCAS.map((a) => <li key={a.id}><Link href="/arcas" aria-label={`Arca ${a.nome}`}><Image src={`/arcas/${a.id}.webp`} alt="" width={560} height={560} sizes="(max-width: 760px) 30vw, 220px" /></Link></li>)}</ul>
        </div>
      </section>

      <section className="leitura-inicio">
        <div className="largura">
          <div><h2>Leitura de hoje</h2><p className="grande">“Lâmpada para os meus pés é tua palavra.”</p><TemaDeHoje /></div>
          <LeituraDeHoje comLink />
        </div>
      </section>

      <section className="projetos-inicio">
        <div className="largura">
          <div className="titulo-linha"><h2>Nossos projetos</h2><Link className="elo" href="/projetos">Ver os projetos</Link></div>
          <div className="projetos-grade">
            {PROJETOS.map((p) => (
              <article key={p.id}>
                <div className="projeto-logo"><Image src={`/projetos/${p.id}.webp`} alt="" width={640} height={400} sizes="200px" /></div>
                <h3>{p.nome}</h3>
                <p>{p.texto}</p>
                <a className="elo" href={p.url} target="_blank" rel="noopener noreferrer">{p.acao}</a>
              </article>
            ))}
          </div>
        </div>
      </section>

      <section className="convite">
        <Image src="/fotos/missao.webp" alt="" fill sizes="100vw" />
        <div className="largura">
          <h2>Queremos ouvir você</h2>
          <p>Envie sua mensagem, pedido de oração ou dúvida. Nossa equipe terá alegria em responder.</p>
          <div className="acoes">
            <Link className="botao claro" href="/fale_conosco">Fale conosco</Link>
            <Link className="botao contorno" href="/contribuicoes">Contribua com a obra</Link>
          </div>
        </div>
      </section>
    </>
  );
}
