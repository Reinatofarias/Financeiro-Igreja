import { test } from "node:test";
import assert from "node:assert/strict";
import { categorySuggester, movementKey, type SuggestCategory } from "../src/lib/finance/suggest.ts";

const cat = (id: string, name: string, kind: "receita" | "despesa", is_active = true, system_code: string | null = null): SuggestCategory => ({ id, name, kind, is_active, system_code });
const CATS = [cat("diz", "Dízimos", "receita"), cat("ofe", "Ofertas", "receita"), cat("ene", "Energia elétrica", "despesa"), cat("agu", "Água", "despesa"), cat("tar", "Tarifas bancárias", "despesa", true, "tarifas"), cat("vel", "Limpeza", "despesa", false)];

test("a mesma pessoa é reconhecida com textos diferentes", () => {
  assert.equal(movementKey("Pix recebido Pessoa Um 123"), "pessoa um");
  assert.equal(movementKey("Transferência recebida pelo Pix - PESSOA UM"), "pessoa um");
});

test("vale primeiro o que já foi feito antes", () => {
  const s = categorySuggester(CATS, [
    { description: "Pix recebido Pessoa Um", category_id: "diz", uses: 3 },
    { description: "Pix recebido Pessoa Um", category_id: "ofe", uses: 1 },
    { description: "Pix recebido Pessoa Dois", category_id: "diz", uses: 1 },
    { description: "Pix recebido Pessoa Dois", category_id: "ofe", uses: 1 },
  ]);
  assert.deepEqual(s("Pix recebido PESSOA UM", 1000), { category_id: "diz", why: "historico" });
  assert.equal(s("Pix recebido Pessoa Dois", 1000), null, "empate não sugere");
  assert.equal(s("Pix enviado Pessoa Um", -1000), null, "saída não herda categoria de entrada");
  assert.equal(s("Pix recebido Pessoa Nova", 1000), null, "quem nunca apareceu fica sem sugestão");
});

test("palavras conhecidas quando não há histórico", () => {
  const s = categorySuggester(CATS, []);
  assert.equal(s("Pagamento NEOENERGIA", -1000)?.category_id, "ene");
  assert.equal(s("CONTA DE ÁGUA", -1000)?.category_id, "agu");
  assert.equal(s("Tarifa Pix", -100)?.category_id, "tar");
  assert.equal(s("Dízimo dezembro", 1000)?.category_id, "diz");
  assert.equal(s("Material de limpeza", -1000), null, "categoria desativada não é sugerida");
  assert.equal(s("Pix recebido", 1000), null);
});
