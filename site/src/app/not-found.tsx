import Link from "next/link";
import { Abertura } from "@/components/abertura";
export default function NaoEncontrada() {
  return <Abertura titulo="Página não encontrada"><p>O endereço pode ter mudado. Volte ao início ou use o menu.</p><Link className="botao claro" href="/">Voltar ao início</Link></Abertura>;
}
