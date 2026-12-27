"use client";
import Image from "next/image";
import { useEffect, useState } from "react";
import { Anel } from "./anel";
import { Icone } from "./icones";

const FOTOS = [
  { src: "/fotos/adriano.webp", alt: "Pastor Adriano prega diante da cruz iluminada", foco: "58% 40%" },
  { src: "/fotos/culto-circulo.webp", alt: "Igreja reunida em pé durante um culto", foco: "50% 50%" },
  { src: "/fotos/erika.webp", alt: "Pastora Érika ministra com o microfone na mão", foco: "70% 40%" },
  { src: "/fotos/elis.webp", alt: "Pastora Elis ora com a mão estendida", foco: "48% 40%" },
  { src: "/fotos/missao-circulo.webp", alt: "Equipe da igreja em ação de rua à noite", foco: "50% 50%" },
];

/** As fotos passam dentro do símbolo da igreja; os pontos marcam em qual foto está. */
export function FotosNoSimbolo() {
  const [i, setI] = useState(0);
  const [parado, setParado] = useState(false);

  useEffect(() => {
    if (parado || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    const t = setInterval(() => { if (!document.hidden) setI((v) => (v + 1) % FOTOS.length); }, 5500);
    return () => clearInterval(t);
  }, [parado]);

  return (
    <div className="simbolo" role="group" aria-label="Fotos da comunidade">
      <Anel aceso={(i + 1) * 3 - 1} />
      <div className="simbolo-fotos">
        {FOTOS.map((f, n) => (
          <Image key={f.src} src={f.src} alt={n === i ? f.alt : ""} fill sizes="(max-width: 900px) 92vw, 48vw" preload={n === 0} data-ativa={n === i} style={{ objectPosition: f.foco }} />
        ))}
      </div>
      <button type="button" className="simbolo-pausa" onClick={() => setParado(!parado)} aria-label={parado ? "Continuar as fotos" : "Pausar as fotos"}>
        <Icone nome={parado ? "tocar" : "pausar"} tam={14} />
      </button>
    </div>
  );
}
