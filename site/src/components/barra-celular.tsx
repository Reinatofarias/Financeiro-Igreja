"use client";
import Link from "next/link";
import { linkWhatsapp, ROTA_IGREJA, VISITA } from "@/lib/conteudo";
import { Icone } from "./icones";
import { useRadio } from "./radio";

/** Atalhos fixos no celular: o que quem visita mais procura, sempre ao alcance do polegar. */
export function BarraCelular() {
  const { tocando, alternar } = useRadio();
  return (
    <nav className="barra-celular" aria-label="Atalhos">
      <Link href={VISITA.href}><Icone nome="calendario" tam={22} />Visite</Link>
      <a href={ROTA_IGREJA} target="_blank" rel="noopener noreferrer"><Icone nome="local" tam={22} />Como chegar</a>
      <button type="button" onClick={alternar}><Icone nome={tocando ? "pausar" : "tocar"} tam={22} />{tocando ? "Pausar" : "Rádio"}</button>
      <a href={linkWhatsapp()} target="_blank" rel="noopener noreferrer"><Icone nome="whatsapp" tam={22} />WhatsApp</a>
    </nav>
  );
}
