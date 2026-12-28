import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { Videos } from "@/components/videos";
import { PODCAST, SERIES, YOUTUBE } from "@/lib/conteudo";
import { buscarCultos, buscarMensagens } from "@/lib/ministracoes";

export const metadata: Metadata = { title: "Ministrações", description: "Assista às mensagens da Comunidade Proclamai no YouTube e ouça no Spotify." };
export const revalidate = 3600;

export default async function Ministracoes() {
  const [mensagens, cultos] = await Promise.all([buscarMensagens(), buscarCultos()]);
  return (
    <>
      <Abertura titulo="Ministrações" foto="/fotos/adriano.webp" foco="58% 40%">
        <p>Assista de novo, compartilhe com alguém ou ouça no caminho.</p>
        <div className="acoes">
          <a className="botao claro" href={YOUTUBE} target="_blank" rel="noopener noreferrer">Canal no YouTube</a>
          <a className="botao contorno" href="#podcast">Ouvir no Spotify</a>
        </div>
      </Abertura>
      <section className="secao">
        <div className="largura">
          <h2>Mensagens recentes</h2>
          {mensagens.length ? <Videos videos={mensagens.slice(0, 12)} destaque /> : (
            <p className="vazio">Os vídeos não puderam ser carregados agora. Assista direto no <a href={YOUTUBE} target="_blank" rel="noopener noreferrer">canal da igreja no YouTube</a>.</p>
          )}
        </div>
      </section>
      <section className="podcast" id="podcast">
        <div className="largura">
          <div>
            <h2>Ouça no Spotify</h2>
            <p>As mensagens em áudio, para ouvir quando e onde quiser.</p>
            <a className="botao" href={PODCAST.url} target="_blank" rel="noopener noreferrer">Seguir no Spotify</a>
          </div>
          <iframe src={`https://open.spotify.com/embed/show/${PODCAST.id}`} title="Podcast da Comunidade Proclamai no Spotify" loading="lazy" allow="autoplay; clipboard-write; encrypted-media; fullscreen; picture-in-picture" />
        </div>
      </section>
      {cultos.length > 0 && (
        <section className="secao">
          <div className="largura">
            <h2>Cultos completos</h2>
            <Videos videos={cultos.slice(0, 3)} />
          </div>
        </section>
      )}
      <section className="series">
        <div className="largura">
          <h2>Por pregador e por série</h2>
          <ul>{SERIES.map((s) => <li key={s.id}><a href={`https://www.youtube.com/playlist?list=${s.id}`} target="_blank" rel="noopener noreferrer">{s.nome}</a></li>)}</ul>
          <p>Todos os vídeos estão no <a href={YOUTUBE} target="_blank" rel="noopener noreferrer">canal da igreja</a>.</p>
        </div>
      </section>
    </>
  );
}
