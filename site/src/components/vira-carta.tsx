"use client";
import { useRef, useState } from "react";
import { flushSync } from "react-dom";
import { Icone } from "./icones";

/** Cartão que vira: ao passar o mouse, ao tocar ou pelo teclado (Enter vira, Esc desvira). */
export function ViraCarta({ nome, frente, children, cor }: { nome: string; frente: React.ReactNode; children: React.ReactNode; cor?: string }) {
  const [virado, setVirado] = useState(false);
  const face = useRef<HTMLButtonElement>(null);
  const verso = useRef<HTMLDivElement>(null);

  // O lado escondido fica fora do teclado e do leitor de tela, então o foco acompanha o lado visível.
  function virar(v: boolean) {
    flushSync(() => setVirado(v));
    (v ? verso : face).current?.focus({ preventScroll: true });
  }

  return (
    <div className="carta" data-virado={virado} style={cor ? ({ "--carta": cor } as React.CSSProperties) : undefined}
      onPointerEnter={(e) => { if (e.pointerType === "mouse") setVirado(true); }}
      onPointerLeave={(e) => { if (e.pointerType === "mouse") setVirado(false); }}
      onKeyDown={(e) => { if (e.key === "Escape" && virado) virar(false); }}
      onBlur={(e) => { if (e.relatedTarget && !e.currentTarget.contains(e.relatedTarget)) setVirado(false); }}>
      <div className="carta-dentro">
        <button ref={face} type="button" className="carta-frente" inert={virado} onClick={() => virar(true)}>
          {frente}
          <span className="carta-nome">{nome}</span>
          <span className="carta-dica"><Icone nome="virar" tam={16} /></span>
        </button>
        <div ref={verso} className="carta-verso" tabIndex={-1} inert={!virado} onClick={(e) => { if (!(e.target as HTMLElement).closest("a")) virar(false); }}>
          <h3>{nome}</h3>
          {children}
        </div>
      </div>
    </div>
  );
}
