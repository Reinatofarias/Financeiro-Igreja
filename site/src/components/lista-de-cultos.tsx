"use client";
import { useSyncExternalStore } from "react";
import { CULTOS } from "@/lib/conteudo";
import { proximoCulto } from "@/lib/proximo";

const assinar = (f: () => void) => { const t = setInterval(f, 60_000); return () => clearInterval(t); };
const minuto = () => Math.floor(Date.now() / 60_000);

/** Os cultos da semana, com o próximo marcado. A data é calculada no aparelho de quem visita. */
export function ListaDeCultos() {
  const agora = useSyncExternalStore(assinar, minuto, () => null);
  const proximo = agora === null ? null : proximoCulto(CULTOS, new Date(agora * 60_000));
  return (
    <ul className="semana">
      {CULTOS.map((c) => (
        <li key={c.dia}>
          <span>{c.dia}</span><strong>{c.hora}</strong><span>{c.nome}</span>
          {proximo?.culto === c && <em>{proximo.quando}</em>}
        </li>
      ))}
    </ul>
  );
}
