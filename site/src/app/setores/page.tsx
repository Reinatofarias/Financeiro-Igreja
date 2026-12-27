import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { SetorLogo } from "@/components/setor-logo";
import { ViraCarta } from "@/components/vira-carta";
import { SETORES } from "@/lib/conteudo";

export const metadata: Metadata = { title: "Setores", description: `Os setores da Comunidade Proclamai: ${SETORES.map((s) => s.nome).join(", ")}.` };

export default function Setores() {
  return (
    <>
      <Abertura titulo="Setores" foto="/fotos/elis.webp" foco="48% 40%"><p>Vire cada cartão para saber o que o setor faz.</p></Abertura>
      <section className="secao">
        <div className="largura cartas quatro">
          {SETORES.map((s) => <ViraCarta key={s.id} nome={s.nome} frente={<SetorLogo id={s.id} />}><p>{s.texto}</p></ViraCarta>)}
        </div>
      </section>
    </>
  );
}
