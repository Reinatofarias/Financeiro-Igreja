import assert from "node:assert/strict";
import { test } from "node:test";
import { anoDoPlano, buscarLeituras, diaDoPlano, LEITURAS } from "../src/lib/leitura.ts";

test("o plano tem um dia para cada dia do ano, sem pular nem repetir", () => {
  assert.equal(LEITURAS.length, 365);
  assert.equal(new Set(LEITURAS.map((l) => l.data)).size, 365);
  assert.equal(LEITURAS[303].data, "31/10");
  assert.equal(LEITURAS[364].data, "31/12");
  assert.ok(LEITURAS.every((l) => l.at && l.nt && l.sab));
});

test("o dia vira à meia-noite de Pernambuco, não de Londres", () => {
  assert.equal(diaDoPlano(new Date("2026-01-01T03:00:00Z")), 1);
  assert.equal(diaDoPlano(new Date("2026-01-02T02:59:00Z")), 1);
  assert.equal(diaDoPlano(new Date("2026-12-27T15:00:00Z")), 361);
  assert.equal(diaDoPlano(new Date("2027-01-01T02:59:00Z")), 365);
  assert.equal(diaDoPlano(new Date("2027-01-01T03:00:00Z")), 1);
  assert.equal(diaDoPlano(new Date("2028-01-01T12:00:00Z")), null);
  assert.equal(anoDoPlano(new Date("2027-01-01T02:59:00Z")), 2026);
  assert.equal(anoDoPlano(new Date("2027-01-01T03:00:00Z")), 2027);
  assert.equal(anoDoPlano(new Date("2028-01-01T12:00:00Z")), 2027);
});

test("a busca ignora acentos e acha mês, data e livro", () => {
  assert.equal(buscarLeituras("genesis 1 e 2")[0].id, 1);
  assert.equal(buscarLeituras("31/12")[0].id, 365);
  assert.equal(buscarLeituras("março").length, 31);
  assert.equal(buscarLeituras("xyz").length, 0);
});
