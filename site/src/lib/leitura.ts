import { temaDoDia, type Tema } from "./despertamento.ts";
import { FIM_DE_2026, PLANO, PLANO_ANO, SEQUENCIAS, SEQUENCIAS_2026, type Trechos } from "./plano.ts";

export const MESES = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho", "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"];

export type Leitura = { id: number; mes: number; data: string; trechos: Trechos };

const DIA = 86_400_000;
/** Data de um dia do plano: 1 é 1º de janeiro, 0 é 31 de dezembro do ano anterior. */
const dataDe = (n: number) => new Date(Date.UTC(PLANO_ANO, 0, n));

// A data sai do número do dia, então nenhum dia do ano fica faltando ou repetido.
export const LEITURAS: Leitura[] = PLANO.map((trechos, i) => {
  const d = dataDe(i + 1);
  const dois = (n: number) => String(n).padStart(2, "0");
  return { id: i + 1, mes: d.getUTCMonth(), data: `${dois(d.getUTCDate())}/${dois(d.getUTCMonth() + 1)}`, trechos };
});

/** Número do dia no plano, no horário de Pernambuco. De -3 a 0 são os últimos dias de 2026. Null quando não há leitura. */
export function diaDoPlano(agora: Date): number | null {
  const [ano, mes, dia] = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Recife" }).format(agora).split("-").map(Number);
  const n = Math.round((Date.UTC(ano, mes - 1, dia) - Date.UTC(PLANO_ANO, 0, 1)) / DIA) + 1;
  return n > -FIM_DE_2026.length && n <= PLANO.length ? n : null;
}

export type LeituraDoDia = { ano: number; id: number; titulo: string; partes: { nome: string; trecho: string }[]; tema: Tema; temaComecou: boolean };

/** Tudo o que aparece na leitura do dia. Antes de o ano começar, o tema é o de janeiro. */
export function leituraDoDia(n: number): LeituraDoDia {
  const novo = n >= 1;
  const d = dataDe(n);
  const trechos = novo ? PLANO[n - 1] : FIM_DE_2026[n + FIM_DE_2026.length - 1];
  const nomes = novo ? SEQUENCIAS : SEQUENCIAS_2026;
  const id = novo ? n : 365 + n;
  return {
    ano: d.getUTCFullYear(),
    id,
    titulo: `Dia ${id}, ${d.getUTCDate() === 1 ? "1º" : d.getUTCDate()} de ${MESES[d.getUTCMonth()].toLowerCase()}`,
    partes: nomes.map((nome, i) => ({ nome, trecho: trechos[i] })).filter((p) => p.trecho),
    tema: novo ? temaDoDia(d.getUTCMonth(), d.getUTCDate()) : temaDoDia(0, 1),
    temaComecou: novo,
  };
}

const simples = (s: string) => s.normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/–/g, "-").toLowerCase();

export function buscarLeituras(termo: string): Leitura[] {
  const t = simples(termo.trim());
  if (!t) return LEITURAS;
  // "Março" é o mês, não o Evangelho de Marcos.
  const mes = MESES.findIndex((m) => simples(m) === t);
  if (mes >= 0) return LEITURAS.filter((l) => l.mes === mes);
  return LEITURAS.filter((l) => simples(`dia ${l.id} ${l.data} ${MESES[l.mes]} ${l.trechos.join(" | ")}`).includes(t));
}
