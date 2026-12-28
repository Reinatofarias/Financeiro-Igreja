import assert from "node:assert/strict";
import { test } from "node:test";
import { buscarLeituras, diaDoPlano, LEITURAS, leituraDoDia } from "../src/lib/leitura.ts";
import { TEMAS } from "../src/lib/despertamento.ts";

const em = (iso: string) => leituraDoDia(diaDoPlano(new Date(`${iso}-03:00`))!);

test("o plano tem um dia para cada dia do ano, sem pular nem repetir", () => {
  assert.equal(LEITURAS.length, 365);
  assert.equal(new Set(LEITURAS.map((l) => l.data)).size, 365);
  assert.equal(LEITURAS[303].data, "31/10");
  assert.equal(LEITURAS[364].data, "31/12");
});

test("o plano passa pelos 1.189 capítulos da Bíblia, sem repetir", () => {
  const capitulos = LEITURAS.flatMap((l) => l.trechos).filter(Boolean).flatMap((t) => t.split("; ")).flatMap((t) => {
    const [, livro, de, ate] = t.match(/^(.+) (\d+)(?:–(\d+))?$/)!;
    return Array.from({ length: Number(ate ?? de) - Number(de) + 1 }, (_, i) => `${livro.replace("Salmos", "Salmo")} ${Number(de) + i}`);
  });
  assert.equal(capitulos.length, 1189);
  assert.equal(new Set(capitulos).size, 1189);
  assert.equal(new Set(capitulos.map((c) => c.replace(/ \d+$/, ""))).size, 66);
});

test("o dia vira à meia-noite de Pernambuco, não de Londres", () => {
  assert.equal(diaDoPlano(new Date("2027-01-01T02:59:00Z")), 0);
  assert.equal(diaDoPlano(new Date("2027-01-01T03:00:00Z")), 1);
  assert.equal(diaDoPlano(new Date("2027-12-31T23:00:00-03:00")), 365);
  assert.equal(diaDoPlano(new Date("2028-01-01T12:00:00Z")), null);
});

test("o plano de 2026 termina antes de o de 2027 começar", () => {
  const ultimo = em("2026-12-31T20:00:00");
  assert.deepEqual([ultimo.ano, ultimo.titulo, ultimo.partes[1].trecho], [2026, "Dia 365, 31 de dezembro", "1 João 1-5"]);
  assert.equal(em("2026-12-28T08:00:00").titulo, "Dia 362, 28 de dezembro");
  const primeiro = em("2027-01-01T08:00:00");
  assert.deepEqual([primeiro.ano, primeiro.titulo], [2027, "Dia 1, 1º de janeiro"]);
  assert.deepEqual(primeiro.partes.map((p) => p.trecho), ["Gênesis 1", "Jó 1", "Mateus 1"]);
  assert.equal(em("2027-01-02T08:00:00").partes.length, 2);
});

test("o tema acompanha o mês e a semana", () => {
  const tema = (iso: string) => { const { tema: t } = em(iso); return [t.mes, t.semana]; };
  assert.equal(TEMAS.length, 12);
  assert.deepEqual(tema("2027-01-07T23:59:00"), [0, 1]);
  assert.deepEqual(tema("2027-01-08T00:00:00"), [0, 2]);
  assert.deepEqual(tema("2027-01-31T23:59:00"), [0, 4]);
  assert.deepEqual(tema("2027-02-01T00:00:00"), [1, 1]);
  assert.deepEqual(tema("2027-12-31T12:00:00"), [11, 4]);
});

test("a busca ignora acentos e acha mês, data e livro", () => {
  assert.equal(buscarLeituras("genesis 4-5")[0].id, 4);
  assert.equal(buscarLeituras("31/12")[0].id, 365);
  assert.equal(buscarLeituras("março").length, 31);
  assert.equal(buscarLeituras("xyz").length, 0);
});
