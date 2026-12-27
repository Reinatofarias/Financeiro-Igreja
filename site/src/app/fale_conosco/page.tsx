import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { Formulario } from "@/components/formulario";
import { IGREJA, linkWhatsapp, REDES } from "@/lib/conteudo";

const intro = "Queremos ouvir você. Envie sua mensagem, pedido de oração ou dúvida. Nossa equipe terá alegria em responder.";
export const metadata: Metadata = { title: "Fale Conosco", description: intro };

export default function FaleConosco() {
  return (
    <>
      <Abertura titulo="Fale Conosco" foto="/fotos/erika.webp" foco="78% 40%"><p>{intro}</p></Abertura>
      <section className="secao">
        <div className="largura contato">
          <Formulario />
          <aside>
            <h2>Outros caminhos</h2>
            <dl className="ficha">
              <div><dt>WhatsApp</dt><dd><a href={linkWhatsapp()} target="_blank" rel="noopener noreferrer">{IGREJA.telefone}</a></dd></div>
              <div><dt>E-mail</dt><dd><a href={`mailto:${IGREJA.email}`}>{IGREJA.email}</a></dd></div>
              {REDES.slice(0, 3).map((r) => <div key={r.nome}><dt>{r.nome}</dt><dd><a href={r.url} target="_blank" rel="noopener noreferrer">{new URL(r.url).pathname.replace(/^\/@?|\/$/g, "")}</a></dd></div>)}
            </dl>
          </aside>
        </div>
      </section>
    </>
  );
}
