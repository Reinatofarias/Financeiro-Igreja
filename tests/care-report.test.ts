import assert from "node:assert/strict";
import { test } from "node:test";
import { average, CARE_KEYS, highlights, versus, type CareMonth } from "../src/lib/care-report.ts";
import { cleanRoute, placeLabel } from "../src/lib/places.ts";

const zero = Object.fromEntries(CARE_KEYS.map((k) => [k, 0])) as CareMonth;

test("relatório: comparações e médias", () => {
  assert.equal(versus(5, 2, "novembro"), "3 a mais que em novembro");
  assert.equal(versus(0, 2, "novembro"), "2 a menos que em novembro");
  assert.equal(versus(0, 0, "novembro"), "Nenhum em novembro também");
  assert.equal(average(10, 0), 0);
  assert.equal(average(25, 2), 13);
});

test("relatório: o que merece conversa", () => {
  assert.deepEqual(highlights({ now: zero, before: zero, arks: [], absent: [], waiting: [] }), []);
  const list = highlights({
    now: { ...zero, visitors: 3, contacted: 2 }, before: zero,
    arks: [{ name: "Éfeso", slug: "efeso", color: "#000", people: 1, meetings: 0, presence: 0, visitors: 0 }],
    absent: [], waiting: [{ name: "Libertai", slug: "libertai", total: 2 }],
  });
  assert.deepEqual(list, ["1 visitante ainda não recebeu contato.", "Sem encontro registrado: Éfeso.", "2 pessoas esperam atendimento nos setores."]);
});

test("erros: o lugar aparece com o nome do menu", () => {
  assert.equal(cleanRoute("/360/(painel)/escalas/[id]/page"), "/360/escalas/[id]");
  assert.equal(placeLabel("/360/escalas/[id]"), "Escalas");
  assert.equal(placeLabel("/financeiro/conciliacao"), "Conciliação");
  assert.equal(placeLabel("banco"), "Ao salvar ou consultar dados");
});
