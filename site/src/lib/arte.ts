import { leituraDoDia, MESES } from "./leitura.ts";
import { PLANO_ANO } from "./plano.ts";

const SEMANA = ["domingo", "segunda-feira", "terça-feira", "quarta-feira", "quinta-feira", "sexta-feira", "sábado"];

export type TextosDaArte = { selo: string; data: string; tema: string; temaCurto: string; frase: string; leituras: string[]; mensagem: string };

/** Textos da arte de um dia do plano, de 1 a 365. */
export function textosDaArte(n: number, link: string): TextosDaArte {
  const l = leituraDoDia(n);
  const semana = SEMANA[new Date(Date.UTC(PLANO_ANO, 0, n)).getUTCDay()];
  const data = `${semana}, ${l.titulo.split(", ")[1]}`;
  const tema = `Despertar para ${l.tema.tema}`;
  const leituras = l.partes.map((p) => p.trecho);
  return {
    selo: `DIA ${String(n).padStart(3, "0")}`,
    data,
    tema: `${MESES[l.tema.mes]}: ${tema}`,
    temaCurto: `${MESES[l.tema.mes]}: ${l.tema.tema[0].toUpperCase()}${l.tema.tema.slice(1)}`,
    frase: l.tema.frase,
    leituras,
    mensagem: `*Leitura bíblica de ${data}*\n\n${leituras.join("\n")}\n\n${tema}\n${link}`,
  };
}
