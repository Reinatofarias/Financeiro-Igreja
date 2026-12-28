import assert from "node:assert/strict";
import { test } from "node:test";
import { addDays, longDate } from "../src/lib/dates.ts";
import { refusalText, rosterCalendar, rosterReminderText, formatSongs, groupMessage, parseSongs, personMessage, safeUrl } from "../src/lib/roster.ts";

const voice = { name: "Igreja Teste", messages: {} };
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
  assert.match(personMessage(voice, head, "Ana Souza", ["Vocal"], "https://x/1"), /Olá, Ana![\s\S]*domingo, 3 de janeiro, às 17:00\nFunção: Vocal[\s\S]*https:\/\/x\/1/);
  const g = groupMessage(head, [{ name: "Vocal", people: ["Ana"] }, { name: "Baixo", people: [] }], [{ title: "M", key: "G" }], null);
  assert.match(g, /\*Vocal:\* Ana/);
  assert.doesNotMatch(g, /Baixo/);
  assert.match(g, /1\. M \(G\)/);
});

test("datas", () => {
  assert.equal(addDays("2026-12-28", 7), "2027-01-04");
  assert.equal(longDate("2027-01-03"), "domingo, 3 de janeiro");
});

test("avisos da escala dizem o que fazer", () => {
  const base = { token: "t", sector: "Adorai", roles: "Vocal, Teclado", starts_at: "18:00:00" };
  const sure = rosterReminderText({ ...base, kind: "vespera", pending: false });
  assert.equal(sure.title, "Sua escala em Adorai é amanhã");
  assert.equal(sure.body, "Amanhã, às 18:00: Vocal, Teclado.");
  assert.match(rosterReminderText({ ...base, kind: "responder", pending: true }).body, /^Daqui a 3 dias.*Toque para responder/);
  assert.equal(refusalText({ roster_id: "r", sector: "Adorai", role: "Vocal", on_date: "2027-01-10" }).url, "/360/escalas/r");
});

test("evento da agenda: horário local, vira o dia e linhas curtas", () => {
  const ics = rosterCalendar({ sector: "Adorai", title: "Vigília; com, todos " + "ã".repeat(60), date: "2026-12-31", time: "23:00", role: "Vocal" }, "id", "https://x.test/1", new Date("2026-12-28T12:00:00Z"));
  assert.match(ics, /DTSTART:20261231T230000\r\nDTEND:20270101T010000\r\n/);
  assert.match(ics, /Vigília\\; com\\, todos/);
  assert.ok(ics.split("\r\n").every((l) => Buffer.byteLength(l) <= 75));
  assert.match(ics.replace(/\r\n /g, ""), /ã{60}\\nhttps:/);
});
