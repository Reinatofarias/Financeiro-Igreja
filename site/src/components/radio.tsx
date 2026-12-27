"use client";
import { createContext, useCallback, useContext, useEffect, useRef, useState } from "react";
import { RADIO } from "@/lib/conteudo";
import { Icone } from "./icones";

type Info = { musica: string; ouvintes: string | null; capa: string | null };
type Ctx = { tocando: boolean; alternar: () => void; info: Info };
const RadioContext = createContext<Ctx | null>(null);
export const useRadio = () => useContext(RadioContext)!;

/** O áudio fica fora das páginas: trocar de página não corta a rádio. */
export function RadioProvider({ children }: { children: React.ReactNode }) {
  const audio = useRef<HTMLAudioElement>(null);
  const [estado, setEstado] = useState<"parado" | "carregando" | "tocando" | "erro">("parado");
  const [visivel, setVisivel] = useState(true);
  const [min, setMin] = useState<boolean | null>(null); // null: aberto no computador, pequeno no celular
  const [info, setInfo] = useState<Info>({ musica: "Programação Proclamai", ouvintes: null, capa: null });

  useEffect(() => {
    let vivo = true;
    const buscar = () => {
      if (document.hidden) return;
      fetch(RADIO.api)
        .then((r) => r.json())
        .then((d) => {
          if (!vivo) return;
          setInfo({ musica: d.musica_atual || "Programação Proclamai", ouvintes: d.ouvintes_conectados != null ? String(d.ouvintes_conectados) : null, capa: /^https:/.test(d.capa_musica) ? d.capa_musica : null });
        })
        .catch(() => {});
    };
    buscar();
    const t = setInterval(buscar, 20_000);
    return () => { vivo = false; clearInterval(t); };
  }, []);

  const tocando = estado === "tocando" || estado === "carregando";
  const alternar = useCallback(() => {
    const a = audio.current;
    if (!a) return;
    setVisivel(true);
    if (!a.paused) {
      a.pause();
      setEstado("parado");
      return;
    }
    setEstado("carregando");
    a.load(); // Transmissão ao vivo: volta sempre no momento atual.
    a.play().catch((e: Error) => { if (e.name !== "AbortError") setEstado("erro"); });
  }, []);

  return (
    <RadioContext.Provider value={{ tocando, alternar, info }}>
      {children}
      <audio ref={audio} src={RADIO.stream} preload="none" onPlaying={() => setEstado("tocando")} onError={() => setEstado((e) => (e === "parado" ? e : "erro"))} />
      {visivel && (
        <Janela min={min} mudarMin={setMin} fechar={() => { audio.current?.pause(); setEstado("parado"); setVisivel(false); }}>
          {/* eslint-disable-next-line @next/next/no-img-element -- a capa vem do servidor da rádio */}
          <img src={info.capa ?? "/projetos/radio-capa.webp"} alt="" width={56} height={56} />
          <div className="radio-info">
            <strong title={info.musica}>{info.musica}</strong>
            <span role="status">
              {estado === "erro" ? "Sem sinal agora. Tente de novo." : estado === "carregando" ? "Conectando..." : info.ouvintes ? `${info.ouvintes} ${info.ouvintes === "1" ? "ouvinte" : "ouvintes"}` : "Ao vivo, 24 horas"}
            </span>
          </div>
          <button type="button" className="radio-play" onClick={alternar} aria-label={tocando ? "Pausar a rádio" : "Ouvir a rádio"}>
            <Icone nome={tocando ? "pausar" : "tocar"} tam={22} />
          </button>
        </Janela>
      )}
    </RadioContext.Provider>
  );
}

function Janela({ min, mudarMin, fechar, children }: { min: boolean | null; mudarMin: (v: boolean) => void; fechar: () => void; children: React.ReactNode }) {
  const caixa = useRef<HTMLDivElement>(null);
  const pos = useRef({ x: 0, y: 0 });

  function arrastar(e: React.PointerEvent<HTMLDivElement>) {
    if ((e.target as HTMLElement).closest("button") || !caixa.current) return;
    const el = caixa.current;
    const alca = e.currentTarget;
    const r = el.getBoundingClientRect();
    const ini = { x: e.clientX, y: e.clientY, px: pos.current.x, py: pos.current.y };
    alca.setPointerCapture(e.pointerId);
    const limite = (v: number, a: number, b: number) => Math.min(Math.max(v, a), Math.max(a, b));
    const mover = (m: PointerEvent) => {
      const dx = limite(m.clientX - ini.x, 8 - r.left, document.documentElement.clientWidth - 8 - r.right);
      const dy = limite(m.clientY - ini.y, 8 - r.top, window.innerHeight - 8 - r.bottom);
      pos.current = { x: ini.px + dx, y: ini.py + dy };
      el.style.translate = `${pos.current.x}px ${pos.current.y}px`;
    };
    const soltar = () => {
      alca.removeEventListener("pointermove", mover);
      alca.removeEventListener("pointerup", soltar);
      alca.removeEventListener("pointercancel", soltar);
    };
    alca.addEventListener("pointermove", mover);
    alca.addEventListener("pointerup", soltar);
    alca.addEventListener("pointercancel", soltar);
  }

  // A posição volta ao canto se a tela mudar de tamanho, para a janela nunca ficar fora dela.
  useEffect(() => {
    const volta = () => { pos.current = { x: 0, y: 0 }; if (caixa.current) caixa.current.style.translate = ""; };
    window.addEventListener("resize", volta);
    return () => window.removeEventListener("resize", volta);
  }, []);

  function alternarMin() {
    const agoraMin = min ?? window.matchMedia("(max-width: 760px)").matches;
    mudarMin(!agoraMin);
  }

  return (
    <div ref={caixa} className="radio" data-min={min === null ? "auto" : min} role="region" aria-label="Rádio Proclamai">
      <div className="radio-topo" onPointerDown={arrastar}>
        <span>Rádio Proclamai</span>
        <button type="button" onClick={alternarMin} aria-label="Minimizar ou abrir a rádio"><Icone nome="minimizar" tam={18} /></button>
        <button type="button" onClick={fechar} aria-label="Fechar a rádio"><Icone nome="fechar" tam={16} /></button>
      </div>
      <div className="radio-corpo">{children}</div>
    </div>
  );
}

export function BotaoRadio({ className = "" }: { className?: string }) {
  const { tocando, alternar } = useRadio();
  return (
    <button type="button" className={className} onClick={alternar}>
      <Icone nome={tocando ? "pausar" : "tocar"} tam={16} />
      {tocando ? "Pausar a rádio" : "Ouvir a rádio"}
    </button>
  );
}
