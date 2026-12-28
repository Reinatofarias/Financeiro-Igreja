import assert from "node:assert/strict";
import test from "node:test";
import { ageLabel, callMessage, codeMessage, familyNotice } from "../src/lib/kids.ts";

const voice = { name: "Igreja Teste", messages: {} };
test("idade em meses e anos, sem adiantar o aniversário", () => {
  assert.equal(ageLabel("2026-12-20", "2026-12-28"), "recém-nascido");
  assert.equal(ageLabel("2026-04-28", "2026-12-28"), "8 meses");
  assert.equal(ageLabel("2025-12-28", "2026-12-28"), "1 ano");
  assert.equal(ageLabel("2025-11-28", "2026-12-28"), "1 ano e 1 mês");
  assert.equal(ageLabel("2022-12-29", "2026-12-28"), "3 anos");
  assert.equal(ageLabel("2022-12-28", "2026-12-28"), "4 anos");
});

test("mensagens usam só o primeiro nome", () => {
  assert.match(codeMessage(voice, "Marta Lima", "Ana Lima", "0482", 7, "https://x.test/f"), /^Olá, Marta! Ana já .*\*0482\*/);
  assert.doesNotMatch(callMessage(voice, "Marta Lima", "Ana Lima"), /Lima/);
});

test("aviso da família não traz nome e abre a página dela", () => {
  assert.deepEqual(familyNotice("chamada", 7, "t"), { title: "O Kids está chamando", body: "Venha até a sala. É sobre o número 7.", url: "/360/familia/t" });
  assert.equal(familyNotice("saida", null, "t").body, "Saída registrada.");
});
