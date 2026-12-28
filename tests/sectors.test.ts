import assert from "node:assert/strict";
import test from "node:test";
import { isConfidential, referralMessage, whenToRefer } from "../src/lib/sectors.ts";

const voice = { name: "Igreja Teste", messages: {} };
test("a mensagem do setor não diz o assunto nem o nome do setor", () => {
  const m = referralMessage(voice, " Rui Ovelha", "Libe Cura");
  assert.match(m, /^Olá, Rui! Aqui é Libe, da Igreja Teste\./);
  assert.doesNotMatch(m, /setor|libertai|aconselhamento/i);
});

test("só o Libertai é sigiloso, e setor desconhecido não quebra", () => {
  assert.equal(isConfidential("libertai"), true);
  assert.equal(isConfidential("adorai"), false);
  assert.equal(whenToRefer("novo-setor"), "");
});
