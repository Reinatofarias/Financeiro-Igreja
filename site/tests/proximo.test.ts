import assert from "node:assert/strict";
import { test } from "node:test";
import { CULTOS } from "../src/lib/conteudo.ts";
import { proximoCulto } from "../src/lib/proximo.ts";

const em = (iso: string) => { const { culto, quando } = proximoCulto(CULTOS, new Date(`${iso}-03:00`)); return `${culto.nome}: ${quando}`; };

test("mostra o próximo culto no horário de Pernambuco", () => {
  assert.equal(em("2026-12-27T14:53:00"), "Culto de Celebração: É hoje");
  assert.equal(em("2026-12-27T17:30:00"), "Culto de Celebração: Começou agora há pouco");
  assert.equal(em("2026-12-27T19:00:00"), "Culto de Oração: Próximo: 01/01");
  assert.equal(em("2026-12-31T23:59:00"), "Culto de Oração: É amanhã");
  assert.equal(em("2027-01-01T21:00:00"), "Culto de Celebração: Próximo: 03/01");
  assert.equal(em("2027-01-02T22:00:00"), "Culto de Celebração: É amanhã");
});
