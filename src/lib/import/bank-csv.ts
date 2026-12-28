// Extrato em CSV de qualquer banco. Cada banco dá um nome às colunas, então elas são reconhecidas pelo cabeçalho.
// Na dúvida o arquivo é recusado com uma explicação: importar com sinal ou data errada é pior do que não importar.
import { decimalToCents, occurrenceKey, parseCsv, StatementParseError, validDate, type ParsedLine, type ParsedStatement } from "./parse.ts";

type Column = "date" | "description" | "detail" | "amount" | "credit" | "debit" | "type" | "balance" | "id";
type Columns = Partial<Record<Column, number>>;

/** Sem acentos, sem "(R$)" e sem pontuação: "Crédito (R$)" vira "credito". */
export function plain(s: string): string {
  return s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase().replace(/\(?r\$\)?/g, " ").replace(/[^a-z0-9]+/g, " ").trim();
}

// Em cada lista, o nome mais específico vem primeiro.
const NAMES: Record<Column, string[]> = {
  date: ["data lancamento", "data do lancamento", "data movimento", "data mov", "data movimentacao", "data da movimentacao", "data transacao", "data da transacao", "data contabil", "data hora", "data e hora", "data", "dt", "date"],
  amount: ["valor lancamento", "valor do lancamento", "valor da transacao", "valor transacao", "valor liquido", "valor", "quantia", "amount"],
  credit: ["credito", "creditos", "entrada", "entradas", "valor credito", "valor entrada"],
  debit: ["debito", "debitos", "saida", "saidas", "valor debito", "valor saida"],
  type: ["tipo lancamento", "tipo de lancamento", "deb cred", "debito credito", "credito debito", "d c", "c d", "dc", "cd", "natureza", "entrada saida", "tipo", "tipo transacao", "tipo de transacao", "tipo da transacao"],
  balance: ["saldo", "saldo apos", "saldo final", "saldo do dia", "saldo conta", "balance"],
  id: ["identificador", "id", "id transacao", "id da transacao", "codigo da transacao", "codigo transacao", "autenticacao", "nr doc", "n documento", "numero documento", "numero do documento", "no documento", "documento", "docto", "dcto", "doc"],
  description: ["descricao", "historico", "lancamento", "transacao", "titulo", "estabelecimento", "description"],
  detail: ["detalhes", "detalhe", "complemento", "favorecido", "beneficiario", "remetente destinatario", "nome"],
};

function matchColumns(cells: string[]): Columns {
  const names = cells.map(plain);
  const cols: Columns = {};
  const used = new Set<number>();
  const take = (c: Column) => {
    for (const n of NAMES[c]) {
      const i = names.findIndex((x, k) => x === n && !used.has(k));
      if (i >= 0) { cols[c] = i; used.add(i); return; }
    }
  };
  for (const c of ["date", "amount", "credit", "debit", "type", "balance", "id", "description", "detail"] as Column[]) take(c);
  // "Histórico" e "Descrição" no mesmo arquivo: guarda os dois.
  if (cols.detail === undefined) {
    const i = names.findIndex((x, k) => !used.has(k) && NAMES.description.includes(x));
    if (i >= 0) cols.detail = i;
  }
  return cols;
}

const isHeader = (c: Columns) => c.date !== undefined && (c.amount !== undefined || (c.credit !== undefined && c.debit !== undefined));

/** Acha o separador e a linha do cabeçalho, pulando o nome do banco, agência e período que vêm antes. */
function findTable(text: string): { rows: string[][]; header: number; cols: Columns } | null {
  for (const sep of [";", ",", "\t", "|"]) {
    const rows = parseCsv(text, sep);
    const header = rows.slice(0, 40).findIndex((r) => r.length > 1 && isHeader(matchColumns(r)));
    if (header >= 0) return { rows, header, cols: matchColumns(rows[header]) };
  }
  return null;
}

export function isBankCsv(text: string): boolean {
  return findTable(text) !== null;
}

/** Vírgula ou ponto decimal, decidido pela coluna inteira. "1.234" sem mais pistas é mil duzentos e trinta e quatro. */
function decimalOf(values: string[]): "," | "." {
  const v = values.map((x) => x.replace(/[^\d.,]/g, "")).filter(Boolean);
  if (v.some((x) => /,\d{1,2}$/.test(x))) return ",";
  if (v.some((x) => /\.\d{1,2}$/.test(x))) return ".";
  return ",";
}

/** Aceita "- R$ 10,00", "10,00-", "(10,00)", "10,00 D" e "10,00 C". */
export function signedCents(raw: string, decimal: "," | "."): number {
  let s = raw.replace(/[−–]/g, "-").replace(/[\s ]/g, "").replace(/R\$/i, "");
  let negative = false;
  const flag = /([DC])$/i.exec(s);
  if (flag) { negative = flag[1].toUpperCase() === "D"; s = s.slice(0, -1); }
  if (/^\(.*\)$/.test(s)) { negative = true; s = s.slice(1, -1); }
  if (s.endsWith("-")) { negative = true; s = s.slice(0, -1); }
  const cents = decimalToCents(s, decimal);
  return negative ? -Math.abs(cents) : cents;
}

function parseDate(raw: string): string | null {
  const s = raw.trim();
  let m = /^(\d{4})[-/](\d{2})[-/](\d{2})(?:\D|$)/.exec(s);
  if (m) return validDate(m[1], m[2], m[3], s);
  m = /^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4}|\d{2})(?:\D|$)/.exec(s);
  if (m) return validDate(m[3].length === 2 ? `20${m[3]}` : m[3], m[2].padStart(2, "0"), m[1].padStart(2, "0"), s);
  m = /^(\d{4})(\d{2})(\d{2})$/.exec(s);
  if (m) return validDate(m[1], m[2], m[3], s);
  return null;
}

/** Resumo curto e estável do texto, para reconhecer o mesmo movimento numa segunda importação. */
function digest(s: string): string {
  let a = 0xdeadbeef, b = 0x41c6ce57;
  for (let i = 0; i < s.length; i++) {
    const ch = s.charCodeAt(i);
    a = Math.imul(a ^ ch, 2654435761);
    b = Math.imul(b ^ ch, 1597334677);
  }
  a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909);
  b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
  return (4294967296 * (2097151 & b) + (a >>> 0)).toString(36);
}

function direction(type: string): 1 | -1 | 0 {
  const t = plain(type);
  if (/^(c|cred|credito|entrada|recebid[oa]|recebimento)$/.test(t)) return 1;
  if (/^(d|deb|debito|saida|enviad[oa]|pagamento)$/.test(t)) return -1;
  return 0;
}

const NOT_A_MOVEMENT = /^(saldo( .*)?|s a l d o|total( .*)?|totais)$/;

export function parseBankCsv(text: string): ParsedStatement {
  const table = findTable(text);
  if (!table) throw new StatementParseError("Não encontrei as colunas de data e valor neste arquivo.");
  const { rows, header, cols } = table;
  const names = rows[header].map(plain);
  if (names.includes("title") && names.includes("amount")) {
    throw new StatementParseError("Este arquivo parece ser a fatura do cartão. Exporte o extrato da conta.");
  }

  const body = rows.slice(header + 1).filter((r) => r.some((c) => c.trim() !== ""));
  const cell = (r: string[], c: Column) => (cols[c] === undefined ? "" : (r[cols[c]] ?? "").trim());
  const money = (["amount", "credit", "debit", "balance"] as Column[]).flatMap((c) => body.map((r) => cell(r, c)));
  const decimal = decimalOf(money);
  const key = occurrenceKey();
  const lines: ParsedLine[] = [];
  let skipped = 0;
  let unsigned = cols.amount !== undefined;

  for (const r of body) {
    // Valor com vírgula sem aspas num arquivo separado por vírgula quebra a linha em colunas demais.
    if (r.slice(rows[header].length).some((c) => c.trim() !== "")) {
      throw new StatementParseError("Há linhas com mais colunas do que o cabeçalho. Exporte o extrato em OFX ou em CSV separado por ponto e vírgula.");
    }
    // Na ordem em que aparecem no arquivo.
    const texts: Column[] = (cols.detail ?? Infinity) < (cols.description ?? Infinity) ? ["detail", "description"] : ["description", "detail"];
    const [text1, text2] = texts.map((c) => cell(r, c));
    if (NOT_A_MOVEMENT.test(plain(text1)) || (!text1 && NOT_A_MOVEMENT.test(plain(text2))) || NOT_A_MOVEMENT.test(plain(cell(r, "date")))) continue;

    const amount = cell(r, "amount"), credit = cell(r, "credit"), debit = cell(r, "debit");
    const date = parseDate(cell(r, "date"));
    if (!date || (!amount && !credit && !debit)) { skipped++; continue; }

    let net: number;
    if (amount) {
      net = signedCents(amount, decimal);
      const dir = direction(cell(r, "type"));
      if (dir !== 0) { net = dir * Math.abs(net); unsigned = false; }
      if (net < 0 || /[CD+]\s*$|^\s*\+/i.test(amount)) unsigned = false;
    } else {
      net = (credit ? Math.abs(signedCents(credit, decimal)) : 0) - (debit ? Math.abs(signedCents(debit, decimal)) : 0);
    }
    if (net === 0) continue;

    const description = [text1, text2 && plain(text2) !== plain(text1) ? text2 : ""].filter(Boolean).join(" · ").replace(/\s+/g, " ") || null;
    const balance = cell(r, "balance");
    lines.push({
      external_id: key(`csv:${date}:${net}:${digest(`${cell(r, "id")}|${plain(description ?? "")}`)}`),
      occurred_at: null,
      posted_date: date,
      available_date: null,
      description,
      kind: null,
      payment_method: description && /\bpix\b/i.test(description) ? "pix" : null,
      gross_cents: null,
      fee_cents: 0,
      net_cents: net,
      balance_after_cents: balance && /\d/.test(balance) ? signedCents(balance, decimal) : null,
    });
  }

  if (lines.length === 0) throw new StatementParseError("O arquivo não tem movimentos com data e valor.");
  const warnings: string[] = [];
  if (skipped) warnings.push(`${skipped} linha${skipped === 1 ? "" : "s"} sem data ou sem valor ${skipped === 1 ? "ficou" : "ficaram"} de fora. Confira no extrato.`);
  if (unsigned && lines.length > 1) warnings.push("O arquivo não mostra o que é entrada e o que é saída, então tudo entrou como entrada. Se houver pagamentos no meio, desfaça e use o OFX do banco.");
  const range = balances(lines);
  return { source: "csv", lines, opening_balance_cents: range?.opening ?? null, closing_balance_cents: range?.closing ?? null, warnings };
}

/** Só confia nos saldos do arquivo quando eles fecham linha a linha, do mais antigo para o mais novo ou o contrário. */
function balances(lines: ParsedLine[]): { opening: number; closing: number } | null {
  if (lines.some((l) => l.balance_after_cents === null)) return null;
  for (const list of [lines, [...lines].reverse()]) {
    const ordered = list.every((l, i) => i === 0 || list[i - 1].posted_date <= l.posted_date);
    const closes = list.every((l, i) => i === 0 || list[i - 1].balance_after_cents! + l.net_cents === l.balance_after_cents);
    if (ordered && closes) return { opening: list[0].balance_after_cents! - list[0].net_cents, closing: list[list.length - 1].balance_after_cents! };
  }
  return null;
}
