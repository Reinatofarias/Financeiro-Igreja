import assert from "node:assert/strict";
import { test } from "node:test";
import { nextSteps } from "../src/lib/next-steps.ts";

// 28/12/2026 é segunda-feira
const today = "2026-12-28";
const ark = { name: "Betel", slug: "betel", weekday: 4, starts_at: "19:30:00", people: 6, visitors: 0, last: "2026-12-24" };
const sector = { name: "Adorai", slug: "adorai", people: 5, waiting: 0, roles: 3, scheduled: true };
const texts = (p: Partial<Parameters<typeof nextSteps>[0]>) => nextSteps({ today, phone: true, arks: [], sectors: [], ...p }).map((s) => s.text);

test("não cobra nada de quem está em dia", () => {
  assert.deepEqual(texts({ arks: [ark], sectors: [sector] }), []);
});

test("cobra o encontro que passou, mas não o de hoje", () => {
  assert.deepEqual(texts({ arks: [{ ...ark, last: "2026-12-17" }] }), ["Registre o encontro de quinta-feira, 24 de dezembro da arca Betel"]);
  assert.deepEqual(texts({ arks: [{ ...ark, weekday: 1, last: "2026-12-21" }] }), []);
});

test("no dia da arca, lembra de chamar os visitantes", () => {
  assert.deepEqual(texts({ arks: [{ ...ark, weekday: 1, last: "2026-12-21", visitors: 2 }] }), ["Chame 2 visitantes para a arca Betel, que é hoje"]);
});

test("quem começa recebe só os primeiros passos", () => {
  assert.deepEqual(texts({ phone: false, arks: [{ ...ark, weekday: null, people: 1, last: undefined }] }), ["Diga o dia e o horário da arca Betel", "Coloque as pessoas da arca Betel", "Coloque o seu WhatsApp na sua conta"]);
});

test("setor: atendimento antes da escala, e escala só para quem usa funções", () => {
  assert.deepEqual(texts({ sectors: [{ ...sector, waiting: 1, scheduled: false }] }), ["1 pessoa espera atendimento em Adorai", "Monte a próxima escala de Adorai"]);
  assert.deepEqual(texts({ sectors: [{ ...sector, roles: 0, scheduled: false }] }), []);
});
