"use client";
import { useState } from "react";
import { IGREJA, linkWhatsapp } from "@/lib/conteudo";
import { Icone } from "./icones";

const ASSUNTOS = ["Mensagem", "Pedido de oração", "Dúvida"];

/** Monta a mensagem e abre o WhatsApp da igreja (ou o e-mail). Nada fica guardado no site. */
export function Formulario() {
  const [enviado, setEnviado] = useState(false);

  function enviar(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget);
    const canal = ((e.nativeEvent as SubmitEvent).submitter as HTMLButtonElement | null)?.value;
    const assunto = String(f.get("assunto"));
    const email = String(f.get("email") ?? "").trim();
    const texto = `${assunto} pelo site\n\nNome: ${f.get("nome")}${email ? `\nE-mail: ${email}` : ""}\n\n${f.get("mensagem")}`;
    if (canal === "email") window.location.href = `mailto:${IGREJA.email}?subject=${encodeURIComponent(`${assunto} pelo site`)}&body=${encodeURIComponent(texto)}`;
    else window.open(linkWhatsapp(texto), "_blank", "noopener");
    setEnviado(true);
  }

  return (
    <form className="formulario" onSubmit={enviar}>
      <fieldset>
        <legend>O que você quer enviar?</legend>
        {ASSUNTOS.map((a, i) => <label key={a}><input type="radio" name="assunto" value={a} defaultChecked={i === 0} />{a}</label>)}
      </fieldset>
      <label>Seu nome<input name="nome" autoComplete="name" required maxLength={120} /></label>
      <label>Seu e-mail (opcional)<input name="email" type="email" autoComplete="email" maxLength={160} /></label>
      <label>Sua mensagem<textarea name="mensagem" rows={5} required maxLength={1500} /></label>
      <div className="acoes">
        <button className="botao" value="whatsapp"><Icone nome="whatsapp" /> Enviar pelo WhatsApp</button>
        <button className="botao contorno" value="email">Enviar por e-mail</button>
      </div>
      <p role="status" className="form-aviso">{enviado && "Sua mensagem foi aberta no aplicativo. Confira e toque em enviar por lá."}</p>
    </form>
  );
}
