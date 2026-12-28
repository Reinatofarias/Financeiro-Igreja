// Sugestão de categoria para um movimento do extrato. Só sugere: quem lança é a pessoa.
// Primeiro vale o que a igreja já fez com movimentos iguais; depois, palavras conhecidas.

export type SuggestCategory = { id: string; name: string; kind: "receita" | "despesa"; is_active: boolean; system_code: string | null };
export type PastChoice = { description: string; category_id: string; uses: number };
export type Suggestion = { category_id: string; why: "historico" | "palavra" };

const plain = (s: string) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();

/** O que identifica quem pagou ou recebeu: sem números, datas nem as palavras que todo banco repete. */
export function movementKey(description: string): string {
  return plain(description)
    .replace(/[^a-z ]+/g, " ")
    .replace(/\b(pix|qr|codigo|cod|recebid[oa]|enviad[oa]|recebimento|envio|transferencia|transf|ted|doc|pagamento|pagto|pgto|pag|compra|debito|credito|automatico|cartao|boleto|conta|com|de|do|da|dos|das|em|para|por|pelo|pela|via|no|na)\b/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

// Palavra no extrato -> começo do nome da categoria (sem acento).
const EXPENSE: [RegExp, string][] = [
  [/\b(tarifa|tar|iof|cesta de servicos)\b/, "tarifas"],
  [/\b(neoenergia|celpe|coelba|cosern|enel|cemig|copel|cpfl|equatorial|energisa|energia|eletrica)\b/, "energia"],
  [/\b(compesa|cagece|caern|cagepa|embasa|sabesp|copasa|sanepar|saneamento|agua)\b/, "agua"],
  [/\b(claro|vivo|tim|oi|brisanet|telecom|internet|telefonica|fibra)\b/, "internet"],
  [/\b(aluguel|locacao|imobiliaria)\b/, "aluguel"],
  [/\b(limpeza)\b/, "limpeza"],
  [/\b(prebenda)\b/, "prebenda"],
  [/\b(darf|das|inss|iptu|receita federal|prefeitura|imposto)\b/, "impostos"],
];
const INCOME: [RegExp, string][] = [
  [/\b(dizimos?)\b/, "dizimo"],
  [/\b(ofertas?)\b/, "oferta"],
  [/\b(rendimentos?|rende)\b/, "rendimento"],
];

export function categorySuggester(categories: SuggestCategory[], history: PastChoice[]) {
  const active = new Map(categories.filter((c) => c.is_active).map((c) => [c.id, c]));
  const votes = new Map<string, Map<string, number>>();
  for (const h of history) {
    const c = active.get(h.category_id);
    const key = movementKey(h.description);
    if (!c || key.length < 3) continue;
    const k = `${c.kind}:${key}`;
    const m = votes.get(k) ?? new Map<string, number>();
    m.set(c.id, (m.get(c.id) ?? 0) + h.uses);
    votes.set(k, m);
  }

  return (description: string | null, netCents: number): Suggestion | null => {
    if (!description) return null;
    const kind = netCents > 0 ? "receita" : "despesa";
    const key = movementKey(description);
    const past = [...(votes.get(`${kind}:${key}`) ?? [])].sort((a, b) => b[1] - a[1]);
    // Empate não é sugestão: a pessoa decide.
    if (past.length && (past.length === 1 || past[0][1] > past[1][1])) return { category_id: past[0][0], why: "historico" };
    if (past.length) return null;
    const text = plain(description).replace(/[^a-z]+/g, " ");
    for (const [word, start] of kind === "receita" ? INCOME : EXPENSE) {
      if (!word.test(text)) continue;
      const found = [...active.values()].find((c) => c.kind === kind && (c.system_code === start || plain(c.name).startsWith(start)));
      if (found) return { category_id: found.id, why: "palavra" };
    }
    return null;
  };
}
