import assert from "node:assert/strict";
import { test } from "node:test";
import { ETAPAS, semanaDoAno, TEMAS } from "../src/lib/despertamento.ts";

const em = (iso: string) => semanaDoAno(new Date(`${iso}-03:00`));

test("o ano tem 12 temas, 48 semanas e uma etapa a cada três meses", () => {
  assert.equal(TEMAS.length, 12);
  assert.equal(new Set(TEMAS.flatMap((t) => t.semanas)).size, 48);
  assert.equal(ETAPAS.length * 3, TEMAS.length);
});

test("a semana vira à meia-noite de Pernambuco e a quarta vai até o fim do mês", () => {
  assert.equal(em("2026-12-31T23:59:00"), -1);
  assert.equal(em("2027-01-01T00:00:00"), 0);
  assert.equal(em("2027-01-07T23:59:00"), 0);
  assert.equal(em("2027-01-08T00:00:00"), 1);
  assert.equal(em("2027-01-31T20:00:00"), 3);
  assert.equal(em("2027-02-07T17:00:00"), 4);
  assert.equal(em("2027-12-31T23:59:00"), 47);
  assert.equal(em("2028-01-01T00:00:00"), 48);
});
