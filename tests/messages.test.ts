import assert from "node:assert/strict";
import { test } from "node:test";
import { brandStyle, readableUnderWhite } from "../src/lib/church.ts";
import { EXAMPLES, MESSAGE_GROUPS, MESSAGES, messageInfo, messageProblem, say, type MessageKey } from "../src/lib/messages.ts";

const keys = Object.keys(MESSAGES) as MessageKey[];

test("todo texto padrão é válido, está em um grupo e só usa palavras com exemplo", () => {
  assert.deepEqual(MESSAGE_GROUPS.flatMap((g) => g.keys).sort(), [...keys].sort());
  for (const k of keys) {
    assert.equal(messageProblem(k, MESSAGES[k].text), null, k);
    for (const v of messageInfo(k).vars) assert.ok(v === "igreja" || v in EXAMPLES, `${k}: ${v}`);
  }
});
test("vale o texto da igreja, e o padrão quando está em branco", () => {
  const vars = { nome: "Ana", crianca: "Davi" };
  assert.equal(say({ name: "Igreja X", messages: { kids_chamar: "Oi, {nome}! {igreja} chama por {crianca}." } }, "kids_chamar", vars), "Oi, Ana! Igreja X chama por Davi.");
  assert.match(say({ name: "Igreja X", messages: { kids_chamar: " " } }, "kids_chamar", vars), /^Olá, Ana! Aqui é do Kids da Igreja X\./);
});
test("um nome com chaves não vira outra troca", () => {
  assert.match(say({ name: "X", messages: {} }, "kids_chamar", { nome: "{crianca}", crianca: "Davi" }), /^Olá, \{crianca\}!/);
});
test("erros do texto", () => {
  assert.match(messageProblem("kids_entrada", "Oi, {nome}")!, /\{codigo\}/);
  assert.match(messageProblem("arca_falta", "Oi, {apelido}")!, /não existe/);
});
test("a cor precisa deixar o texto branco legível", () => {
  assert.equal(readableUnderWhite("#6e0d1d"), true);
  assert.equal(readableUnderWhite("#ffcc00"), false);
  assert.equal(brandStyle("red;}"), undefined);
});
