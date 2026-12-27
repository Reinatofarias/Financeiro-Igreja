import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { CULTOS, IGREJA, linkWhatsapp, ROTA_IGREJA } from "@/lib/conteudo";

export const metadata: Metadata = { title: "Localização", description: `${IGREJA.endereco}, ${IGREJA.bairro}. Veja no mapa como chegar.` };

export default function Localizacao() {
  return (
    <>
      <Abertura titulo="Localização"><p>Encontre nossa igreja no mapa e saiba como chegar.</p></Abertura>
      <section className="secao">
        <div className="largura local">
          <div>
            <h2>{IGREJA.endereco}</h2>
            <p className="grande">{IGREJA.bairro}</p>
            <div className="acoes"><a className="botao" href={ROTA_IGREJA} target="_blank" rel="noopener noreferrer">Traçar a rota</a></div>
            <dl className="ficha">
              {CULTOS.map((c) => <div key={c.dia}><dt>{c.nome}</dt><dd>{c.dia}, {c.hora}</dd></div>)}
              <div><dt>Telefone</dt><dd><a href={linkWhatsapp()} target="_blank" rel="noopener noreferrer">{IGREJA.telefone}</a></dd></div>
              <div><dt>E-mail</dt><dd><a href={`mailto:${IGREJA.email}`}>{IGREJA.email}</a></dd></div>
            </dl>
          </div>
          <iframe src={IGREJA.mapa} title="Mapa da igreja" loading="lazy" allowFullScreen referrerPolicy="no-referrer-when-downgrade" />
        </div>
      </section>
    </>
  );
}
