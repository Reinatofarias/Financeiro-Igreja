"use client";
import Link from "next/link";
import { useState } from "react";
import { SETORES } from "@/lib/conteudo";
import { SetorLogo } from "./setor-logo";

/** Escolha um setor na grade e o painel vira para mostrar o que ele faz. */
export function ExploradorDeSetores() {
  const [id, setId] = useState(SETORES[0].id);
  const s = SETORES.find((x) => x.id === id)!;
  return (
    <div className="explorador">
      <div className="explorador-painel" aria-live="polite">
        <div key={s.id}>
          <SetorLogo id={s.id} />
          <h3>{s.nome}</h3>
          <p>{s.texto}</p>
        </div>
        <Link className="elo" href="/setores">Ver todos os setores</Link>
      </div>
      <ul>
        {SETORES.map((x) => (
          <li key={x.id}>
            <button type="button" aria-pressed={x.id === id} onClick={() => setId(x.id)} onPointerEnter={(e) => { if (e.pointerType === "mouse") setId(x.id); }}>
              <SetorLogo id={x.id} /><span>{x.nome}</span>
            </button>
          </li>
        ))}
      </ul>
    </div>
  );
}
