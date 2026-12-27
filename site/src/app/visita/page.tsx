import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { FormVisita } from "@/components/form-visita";
import { ListaDeCultos } from "@/components/lista-de-cultos";
import { SetorLogo } from "@/components/setor-logo";
import { CULTOS, IGREJA, ROTA_IGREJA, SETORES } from "@/lib/conteudo";

export const metadata: Metadata = {
  title: "Planeje sua visita",
  description: `Primeira vez na Proclamai? Cultos ${CULTOS.map((c) => `${c.dia.toLowerCase()} às ${c.hora}`).join(" e ")}, ${IGREJA.endereco}, ${IGREJA.bairro}.`,
};

const RECEBEM = ["consolidacao", "diaconato", "kids"].map((id) => SETORES.find((s) => s.id === id)!);

export default function Visita() {
  return (
    <>
      <Abertura titulo="Planeje sua visita" foto="/fotos/culto-circulo.webp" foco="50% 50%">
        <p>É a sua primeira vez? Veja quando e onde nos encontrar e quem vai receber você.</p>
      </Abertura>
      <section className="secao">
        <div className="largura visita">
          <div>
            <h2>Quando</h2>
            <ListaDeCultos />
          </div>
          <div id="onde">
            <h2>Onde</h2>
            <p className="grande">{IGREJA.endereco}<br />{IGREJA.bairro}</p>
            <div className="acoes"><a className="botao" href={ROTA_IGREJA} target="_blank" rel="noopener noreferrer">Traçar a rota</a></div>
          </div>
          <iframe src={IGREJA.mapa} title="Mapa da igreja" loading="lazy" allowFullScreen referrerPolicy="no-referrer-when-downgrade" />
        </div>
      </section>
      <section className="secao recebem">
        <div className="largura">
          <h2>Quem recebe você</h2>
          <ul>{RECEBEM.map((s) => <li key={s.id}><SetorLogo id={s.id} /><h3>{s.nome}</h3><p>{s.texto}</p></li>)}</ul>
        </div>
      </section>
      <section className="secao">
        <div className="largura visita">
          <div>
            <h2>Avise que você vem</h2>
            <p className="grande">Mande uma mensagem e a nossa equipe já espera por você. Se tiver alguma dúvida, pergunte por lá também.</p>
          </div>
          <FormVisita />
        </div>
      </section>
    </>
  );
}
