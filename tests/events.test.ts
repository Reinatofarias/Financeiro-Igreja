import assert from "node:assert/strict";
import test from "node:test";
import { attendeeText, localParts, shareText, whenLabel } from "../src/lib/events.ts";

const start = "2027-01-16T22:00:00Z"; // 19h em Pernambuco

const voice = { name: "Igreja Teste", messages: {} };
test("horário do evento no fuso da igreja", () => {
  assert.deepEqual(localParts("2027-01-17T01:30:00Z"), { date: "2027-01-16", time: "22:30" });
  assert.equal(whenLabel(start, null), "sábado, 16 de janeiro, às 19:00");
  assert.equal(whenLabel(start, "2027-01-17T01:00:00Z"), "sábado, 16 de janeiro, das 19:00 às 22:00");
  assert.equal(whenLabel(start, "2027-01-17T04:00:00Z"), "sábado, 16 de janeiro, das 19:00 às 01:00");
  assert.equal(whenLabel(start, "2027-01-17T15:00:00Z"), "sábado, 16 de janeiro, 19:00, até domingo, 17 de janeiro, 12:00");
});

test("mensagens do evento", () => {
  const e = { title: "Conferência", starts_at: start, ends_at: null, location: "Igarassu", registration: true };
  assert.equal(shareText(e, "https://x.y/z"), "*Conferência*\n\nsábado, 16 de janeiro, às 19:00\nIgarassu\n\nInscreva-se: https://x.y/z");
  assert.match(shareText({ ...e, registration: false }, "u"), /Saiba mais: u$/);
  assert.match(attendeeText(voice, "Ana Lima", "Rui Pastor", "Conferência", true), /^Olá, Ana! Aqui é Rui, .*foi cancelado\.$/);
});
