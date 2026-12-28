"use client";

import Image from "next/image";
import { useRef, useState } from "react";
import type { Video } from "@/lib/ministracoes";
import { Icone } from "./icones";

const dia = new Intl.DateTimeFormat("pt-BR", { timeZone: "America/Recife", day: "numeric", month: "long", year: "numeric" });

/** Capas dos vídeos. O player do YouTube só carrega quando a pessoa toca em uma delas. */
export function Videos({ videos, destaque }: { videos: Video[]; destaque?: boolean }) {
  const janela = useRef<HTMLDialogElement>(null);
  const [aberto, setAberto] = useState<Video | null>(null);
  return (
    <>
      <ul className="videos" data-destaque={destaque}>
        {videos.map((v, i) => (
          <li key={v.id}>
            <a
              href={`https://www.youtube.com/watch?v=${v.id}`}
              target="_blank"
              rel="noopener noreferrer"
              onClick={(e) => {
                if (e.metaKey || e.ctrlKey || e.shiftKey) return;
                e.preventDefault();
                setAberto(v);
                janela.current?.showModal();
              }}
            >
              <span className="video-capa">
                <Image src={`https://i.ytimg.com/vi/${v.id}/hq720.jpg`} alt="" fill sizes={destaque && i === 0 ? "(max-width: 900px) 100vw, 52rem" : "(max-width: 760px) 100vw, 26rem"} />
                <span className="video-tocar"><Icone nome="tocar" tam={24} /></span>
              </span>
              <strong>{v.titulo}</strong>
              <span className="video-dados">{v.pregador && <>{v.pregador}<br /></>}<time dateTime={v.data}>{dia.format(new Date(v.data))}</time></span>
            </a>
          </li>
        ))}
      </ul>
      <dialog ref={janela} className="video-janela" aria-label={aberto?.titulo} onClose={() => setAberto(null)} onClick={(e) => e.target === e.currentTarget && janela.current?.close()}>
        {aberto && (
          <div>
            <button type="button" onClick={() => janela.current?.close()}><Icone nome="fechar" tam={22} /> Fechar</button>
            <iframe src={`https://www.youtube-nocookie.com/embed/${aberto.id}?autoplay=1&rel=0`} title={aberto.titulo} allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowFullScreen />
          </div>
        )}
      </dialog>
    </>
  );
}
