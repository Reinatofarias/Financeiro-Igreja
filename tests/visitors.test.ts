import assert from "node:assert/strict";
import { test } from "node:test";
import { isOpen, OPEN_STEPS, stepMessage, TRAIL, visitorReminderText } from "../src/lib/visitors.ts";

const voice = { name: "Igreja Teste", messages: {} };
test("a trilha segue até a pessoa fazer parte da igreja", () => {
  assert.deepEqual(OPEN_STEPS.map((s) => TRAIL[s].next), ["conversa", "arca", "integrado"]);
  assert.equal(isOpen("integrado"), false);
});
test("a mensagem usa só o primeiro nome dos dois", () => {
  assert.match(stepMessage(voice, "boas_vindas", " Ana  Visita", "Cida Consolida"), /^Olá, Ana! Aqui é Cida, /);
});
test("o aviso leva só quantidades", () => {
  assert.equal(visitorReminderText({ mine: 1, unassigned: 0 }).body, "1 visitante com você.");
  assert.equal(visitorReminderText({ mine: 2, unassigned: 1 }).body, "2 visitantes com você. 1 visitante sem ninguém cuidando.");
});
