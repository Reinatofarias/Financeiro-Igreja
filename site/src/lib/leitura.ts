import { PLANO, PLANO_ANOS } from "./plano.ts";

export const MESES = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"];

export type Leitura = { id: number; mes: number; data: string; at: string; nt: string; sab: string };

// A data sai do número do dia, então nenhum dia do ano fica faltando ou repetido.
export const LEITURAS: Leitura[] = PLANO.map(([at, nt, sab], i) => {
  const d = new Date(Date.UTC(PLANO_ANOS[0], 0, i + 1));
  const dois = (n: number) => String(n).padStart(2, "0");
  return { id: i + 1, mes: d.getUTCMonth(), data: `${dois(d.getUTCDate())}/${dois(d.getUTCMonth() + 1)}`, at, nt, sab };
});

const dataLocal = (agora: Date) => new Intl.DateTimeFormat("en-CA", { timeZone: "America/Recife" }).format(agora).split("-").map(Number);

/** Ano do plano em andamento, no horário de Pernambuco. Depois do último, continua nele. */
export const anoDoPlano = (agora: Date): number => Math.min(dataLocal(agora)[0], PLANO_ANOS[PLANO_ANOS.length - 1]);

/** Número do dia no plano, no horário de Pernambuco. Null fora dos anos do plano. */
export function diaDoPlano(agora: Date): number | null {
  const [ano, mes, dia] = dataLocal(agora);
  if (!PLANO_ANOS.includes(ano)) return null;
  return Math.round((Date.UTC(ano, mes - 1, dia) - Date.UTC(ano, 0, 1)) / 86_400_000) + 1;
}

const semAcento = (s: string) => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();

export function buscarLeituras(termo: string): Leitura[] {
  const t = semAcento(termo.trim());
  if (!t) return LEITURAS;
  // "Março" é o mês, não o Evangelho de Marcos.
  const mes = MESES.findIndex((m) => semAcento(m) === t);
  if (mes >= 0) return LEITURAS.filter((l) => l.mes === mes);
  return LEITURAS.filter((l) => semAcento(`dia ${l.id} ${l.data} ${MESES[l.mes]} ${l.at} | ${l.nt} | ${l.sab}`).includes(t));
}
