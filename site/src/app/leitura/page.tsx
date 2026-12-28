import type { Metadata } from "next";
import localFont from "next/font/local";
import { Abertura } from "@/components/abertura";
import { Jornada, TemaDaSemana } from "@/components/despertamento";
import { Icone } from "@/components/icones";
import { LeituraDeHoje, PlanoDeLeitura } from "@/components/leitura";
import { TEMA_ANO, TEMA_INTRO, TEMA_PDF, TEMA_PROPOSTA } from "@/lib/despertamento";

// O letreiro das artes de 2027.
const letreiro = localFont({ src: "../despertamento.ttf", variable: "--fonte-letreiro" });

export const metadata: Metadata = { title: `Despertamento ${TEMA_ANO}: temas do ano e leitura bíblica`, description: `${TEMA_INTRO} Veja o tema de cada mês e semana e a leitura bíblica do dia.` };

export default function Leitura() {
  return (
    <div className={letreiro.variable}>
      <Abertura titulo={<span className="letreiro">Despertamento <span>{TEMA_ANO}</span></span>} foto="/fotos/adriano.webp" foco="58% 40%">
        <p>{TEMA_INTRO}</p>
        <TemaDaSemana />
        <div className="acoes">
          <a className="botao claro" href="#temas">Ver os temas do ano</a>
          <a className="botao contorno" href="#leitura">Leitura de hoje</a>
          <a className="botao contorno" href={TEMA_PDF} download><Icone nome="baixar" /> Baixar o PDF</a>
        </div>
      </Abertura>
      <Jornada />
      <section className="versiculo"><div className="largura"><p>{TEMA_PROPOSTA}</p></div></section>
      <section id="leitura" className="leitura-inicio">
        <div className="largura">
          <div><h2>Leitura bíblica do dia</h2><p className="grande">“Lâmpada para os meus pés é tua palavra.”</p></div>
          <LeituraDeHoje />
        </div>
      </section>
      <section className="secao"><div className="largura"><PlanoDeLeitura /></div></section>
    </div>
  );
}
