import Image from "next/image";
import Link from "next/link";
import { FotosNoSimbolo } from "@/components/hero";
import { LeituraDeHoje } from "@/components/leitura";
import { BotaoRadio } from "@/components/radio";
import { SetorLogo } from "@/components/setor-logo";
import { ARCAS, CULTOS, IGREJA, PASTORES, PRINCIPIOS, PROJETOS, QUEM_SOMOS, ROTA_IGREJA, SETORES } from "@/lib/conteudo";

export default function Inicio() {
  return (
    <>
      <section className="hero">
        <div className="largura">
          <div className="hero-texto">
            <h1>Comunidade Proclamai</h1>
            <p className="hero-sub">{IGREJA.subtitulo}</p>
            <p className="hero-desc">{IGREJA.descricao}</p>
            <div className="acoes">
              <Link className="botao claro" href="/sobre">Conheça a Comunidade</Link>
              <Link className="botao contorno" href="/eventos">Veja nossa programação</Link>
            </div>
          </div>
          <FotosNoSimbolo />
        </div>
      </section>

      <section className="cultos" aria-labelledby="t-cultos">
        <div className="largura">
          <h2 id="t-cultos">Venha estar com a gente</h2>
          <ul>
            {CULTOS.map((c) => <li key={c.dia}><span>{c.dia}</span><strong>{c.hora}</strong><span>{c.nome}</span></li>)}
          </ul>
          <div className="cultos-onde">
            <p>{IGREJA.endereco}<br />{IGREJA.bairro}</p>
            <a className="botao" href={ROTA_IGREJA} target="_blank" rel="noopener noreferrer">Como chegar</a>
          </div>
        </div>
      </section>

      <section className="quem">
        <div className="largura">
          <div>
            <h2>Quem somos</h2>
            <p className="grande">{QUEM_SOMOS}</p>
            <Link className="elo" href="/sobre">Conheça nossa história</Link>
          </div>
          <Image src="/fotos/missao.webp" alt="Equipe da igreja distribui alimentos numa praça à noite" width={1600} height={963} sizes="(max-width: 900px) 100vw, 55vw" />
          <dl className="principios">
            {PRINCIPIOS.map((p) => <div key={p.nome}><dt>{p.nome}</dt><dd>{p.texto}</dd></div>)}
          </dl>
        </div>
      </section>

      <section className="mural">
        <div className="largura">
          <div className="titulo-linha"><h2>Doze setores, um só corpo</h2><Link className="elo" href="/setores">O que cada setor faz</Link></div>
          <ul>{SETORES.map((s) => <li key={s.id}><Link href="/setores"><SetorLogo id={s.id} /><span>{s.nome}</span></Link></li>)}</ul>
        </div>
      </section>

      <section className="pastores-inicio">
        <div className="largura">
          <div className="titulo-linha"><h2>Nossos pastores</h2><Link className="elo" href="/pastores">Conheça cada um</Link></div>
          <ul>
            {PASTORES.map((p) => (
              <li key={p.nome}><Link href="/pastores"><Image src={p.foto} alt="" width={1080} height={1080} sizes="(max-width: 760px) 80vw, 33vw" style={{ objectPosition: p.foco }} /><strong>{p.nome}</strong></Link></li>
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
          <ul>{ARCAS.map((a) => <li key={a.id}><Image src={`/arcas/${a.id}.webp`} alt={a.nome} width={560} height={560} sizes="(max-width: 760px) 30vw, 220px" /></li>)}</ul>
        </div>
      </section>

      <section className="leitura-inicio">
        <div className="largura">
          <div><h2>Leitura de hoje</h2><p className="grande">“Lâmpada para os meus pés é tua palavra.”</p></div>
          <LeituraDeHoje comLink />
        </div>
      </section>

      <section className="projetos-inicio">
        <div className="largura">
          <div className="titulo-linha"><h2>Nossos projetos</h2><Link className="elo" href="/projetos">Ver os projetos</Link></div>
          <ul>
            {PROJETOS.map((p) => (
              <li key={p.id}>
                <div className="projeto-logo"><Image src={`/projetos/${p.id}.webp`} alt="" width={640} height={400} sizes="200px" /></div>
                <h3>{p.nome}</h3>
                <p>{p.texto}</p>
                {p.id === "radio" ? <BotaoRadio className="elo" /> : <a className="elo" href={p.url} target="_blank" rel="noopener noreferrer">{p.acao}</a>}
              </li>
            ))}
          </ul>
        </div>
      </section>

      <section className="convite">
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
