"use client";
import { useState } from "react";
import { Icone } from "./icones";

export function ChaveCopiavel({ tipo, chave }: { tipo: string; chave: string }) {
  const [estado, setEstado] = useState<"" | "ok" | "erro">("");
  async function copiar() {
    try { await navigator.clipboard.writeText(chave); setEstado("ok"); } catch { setEstado("erro"); }
    setTimeout(() => setEstado(""), 2500);
  }
  return (
    <div className="chave">
      <span>{tipo}</span>
      <code>{chave.split(/(?=@)/).map((parte, i) => <span key={i}>{i > 0 && <wbr />}{parte}</span>)}</code>
      <button type="button" onClick={copiar} aria-label={`Copiar ${tipo} ${chave}`}>
        <Icone nome={estado === "ok" ? "certo" : "copiar"} tam={18} />
        <span role="status">{estado === "ok" ? "Copiado" : estado === "erro" ? "Copie à mão" : "Copiar"}</span>
      </button>
    </div>
  );
}
