// Planilha de pessoas: arquivo CSV ou células copiadas do Excel e do Google Planilhas. As colunas são reconhecidas pelo título.
import { plain } from "./import/bank-csv.ts";
import { parseCsv } from "./import/parse.ts";

export type ImportPerson = { name: string; phone: string; email: string; birth: string; kind: string; guardian_name: string; guardian_phone: string; sector: string; ark: string };
export type ImportRow = { person: ImportPerson; warnings: string[] };
type Group = { id: string; name: string };
type Column = keyof ImportPerson;

export const IMPORT_HEADER = ["Nome", "WhatsApp", "E-mail", "Nascimento", "Tipo", "Setor", "Arca", "Responsável", "WhatsApp do responsável"];
export const IMPORT_LIMIT = 1000;

const NAMES: Record<Column, string[]> = {
  guardian_phone: ["whatsapp do responsavel", "telefone do responsavel", "celular do responsavel", "telefone responsavel", "whatsapp responsavel"],
  guardian_name: ["responsavel", "nome do responsavel", "nome responsavel", "mae", "pai", "pais"],
  name: ["nome completo", "nome", "nome e sobrenome", "pessoa", "membro", "nome do membro"],
  phone: ["whatsapp", "telefone", "celular", "fone", "contato", "tel", "zap", "telefone celular", "numero"],
  email: ["e mail", "email"],
  birth: ["nascimento", "data de nascimento", "data nascimento", "aniversario", "dt nascimento", "nasc"],
  kind: ["tipo", "situacao", "vinculo", "categoria"],
  sector: ["setor", "ministerio", "departamento"],
  ark: ["arca", "celula", "grupo"],
};

export class PeopleSheetError extends Error {}

function columnsOf(cells: string[]): Partial<Record<Column, number>> {
  const names = cells.map(plain);
  const cols: Partial<Record<Column, number>> = {};
  for (const c of Object.keys(NAMES) as Column[]) {
    const i = names.findIndex((n, k) => NAMES[c].includes(n) && !Object.values(cols).includes(k));
    if (i >= 0) cols[c] = i;
  }
  return cols;
}

/** "10/05/1990", "10-5-90" ou "1990-05-10" vira AAAA-MM-DD. O que não dá para entender passa adiante, e o banco acusa a linha. */
export function birthToIso(raw: string, year: number): string {
  const s = raw.trim();
  const m = /^(\d{1,2})[/.-](\d{1,2})[/.-](\d{4}|\d{2})$/.exec(s);
  if (!m) return /^\d{4}-\d{2}-\d{2}/.test(s) ? s.slice(0, 10) : s;
  const y = m[3].length === 4 ? m[3] : String(Number(m[3]) + (Number(m[3]) > year % 100 ? 1900 : 2000));
  return `${y}-${m[2].padStart(2, "0")}-${m[1].padStart(2, "0")}`;
}

function kindOf(raw: string, fallback: string): string {
  const k = plain(raw);
  if (!k) return fallback;
  return ["visitante", "congregado", "membro"].find((x) => k.startsWith(x.slice(0, -1))) ?? k;
}

export function parsePeople(text: string, groups: { sectors: Group[]; arks: Group[] }, fallbackKind: string, year: number): ImportRow[] {
  if (/^(PK\u0003|\u00d0\u00cf|%PDF)/.test(text)) throw new PeopleSheetError("Este é um arquivo do Excel ou um PDF. Abra a planilha, copie as células com os títulos e cole no campo abaixo.");
  if (!text.trim()) throw new PeopleSheetError("Escolha o arquivo ou cole as células da planilha.");
  for (const sep of ["\t", ";", ","]) {
    const rows = parseCsv(text.replace(/^\uFEFF/, ""), sep);
    const head = rows.slice(0, 10).findIndex((r) => columnsOf(r).name !== undefined);
    // Um título sozinho na linha só vale quando nenhum separador divide melhor.
    if (head < 0 || (rows[head].length === 1 && /[;,\t]/.test(rows[head][0]))) continue;
    const cols = columnsOf(rows[head]);
    const body = rows.slice(head + 1).filter((r) => r.some((c) => c.trim()));
    if (!body.length) throw new PeopleSheetError("A planilha só tem os títulos. Preencha as pessoas nas linhas de baixo.");
    if (body.length > IMPORT_LIMIT) throw new PeopleSheetError(`A planilha tem ${body.length.toLocaleString("pt-BR")} pessoas. Importe até ${IMPORT_LIMIT.toLocaleString("pt-BR")} por vez.`);
    return body.map((r) => {
      const cell = (c: Column) => (cols[c] === undefined ? "" : (r[cols[c]!] ?? "").trim());
      const warnings: string[] = [];
      const group = (c: "sector" | "ark", list: Group[], label: string) => {
        const name = plain(cell(c)).replace(/^(arca|setor) /, "");
        if (!name) return "";
        const found = list.find((g) => plain(g.name).replace(/^(arca|setor) /, "") === name);
        if (!found) warnings.push(`${label} “${cell(c)}” não existe: entra sem ${label.toLowerCase()}.`);
        return found?.id ?? "";
      };
      return {
        person: {
          name: cell("name"), phone: cell("phone").replace(/\D/g, ""), email: cell("email").toLowerCase(), birth: birthToIso(cell("birth"), year), kind: kindOf(cell("kind"), fallbackKind),
          guardian_name: cell("guardian_name"), guardian_phone: cell("guardian_phone").replace(/\D/g, ""), sector: group("sector", groups.sectors, "Setor"), ark: group("ark", groups.arks, "Arca"),
        },
        warnings,
      };
    });
  }
  throw new PeopleSheetError("Não encontrei a coluna Nome. A primeira linha precisa ter os títulos, como no modelo.");
}
