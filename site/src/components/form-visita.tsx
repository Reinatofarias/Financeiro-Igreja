"use client";
import { useState } from "react";
import { CULTOS, linkWhatsapp } from "@/lib/conteudo";
import { Icone } from "./icones";

/** Avisa a igreja pelo WhatsApp. Nada fica guardado no site. */
export function FormVisita() {
  const [aberto, setAberto] = useState(false);
  function enviar(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const texto = `Olá! Meu nome é ${String(f.get("nome")).trim()} e quero visitar a Proclamai no ${f.get("culto")}.${f.get("criancas") ? " Vou levar crianças." : ""}`;
    window.open(linkWhatsapp(texto), "_blank", "noopener");
    setAberto(true);
  }
  return (
    <form className="formulario" onSubmit={enviar}>
      <fieldset>
        <legend>Quando você quer vir?</legend>
        {CULTOS.map((c, i) => <label key={c.dia}><input type="radio" name="culto" value={`${c.nome}, ${c.dia.toLowerCase()} às ${c.hora}`} defaultChecked={i === CULTOS.length - 1} />{c.dia}, {c.hora}</label>)}
      </fieldset>
      <label>Seu nome<input name="nome" autoComplete="name" required maxLength={120} /></label>
      <label className="marca-caixa"><input type="checkbox" name="criancas" />Vou levar crianças</label>
      <button className="botao"><Icone nome="whatsapp" /> Avisar que eu vou</button>
      <p role="status" className="form-aviso">{aberto && "O WhatsApp foi aberto com a mensagem pronta. É só tocar em enviar."}</p>
    </form>
  );
}
