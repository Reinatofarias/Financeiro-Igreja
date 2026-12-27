import assert from "node:assert/strict";
import { test } from "node:test";
import { addDays, longDate } from "../src/lib/dates.ts";
import { formatSongs, groupMessage, parseSongs, personMessage, safeUrl } from "../src/lib/roster.ts";

test("músicas: nome, tom e link em qualquer ordem", () => {
  assert.deepEqual(parseSongs("Grande é o Senhor | G | https://youtu.be/x\n\n  Ousado Amor|https://a.b/c| Bm \nSó o nome"), [
    { title: "Grande é o Senhor", key: "G", url: "https://youtu.be/x" },
    { title: "Ousado Amor", key: "Bm", url: "https://a.b/c" },
    { title: "Só o nome" },
  ]);
  const songs = parseSongs("A | G | https://a.b");
  assert.deepEqual(parseSongs(formatSongs(songs)), songs);
});

test("link de música só abre endereço da web", () => {
  assert.equal(safeUrl("javascript:alert(1)"), undefined);
  assert.equal(safeUrl("https://a.b"), "https://a.b");
});

test("mensagens da escala", () => {
  const head = { sector: "Adorai", title: "Culto", date: "2027-01-03", time: "17:00" };
  assert.match(personMessage(head, "Ana Souza", ["Vocal"], "https://x/1"), /Olá, Ana![\s\S]*domingo, 3 de janeiro, às 17:00\nFunção: Vocal[\s\S]*https:\/\/x\/1/);
  const g = groupMessage(head, [{ name: "Vocal", people: ["Ana"] }, { name: "Baixo", people: [] }], [{ title: "M", key: "G" }], null);
  assert.match(g, /\*Vocal:\* Ana/);
  assert.doesNotMatch(g, /Baixo/);
  assert.match(g, /1\. M \(G\)/);
});

test("datas", () => {
  assert.equal(addDays("2026-12-28", 7), "2027-01-04");
  assert.equal(longDate("2027-01-03"), "domingo, 3 de janeiro");
});
