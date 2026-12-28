import assert from "node:assert/strict";
import test from "node:test";
import { ageLabel, callMessage, codeMessage } from "../src/lib/kids.ts";

test("idade em meses e anos, sem adiantar o aniversário", () => {
  assert.equal(ageLabel("2026-12-20", "2026-12-28"), "recém-nascido");
  assert.equal(ageLabel("2026-04-28", "2026-12-28"), "8 meses");
  assert.equal(ageLabel("2025-12-28", "2026-12-28"), "1 ano");
  assert.equal(ageLabel("2025-11-28", "2026-12-28"), "1 ano e 1 mês");
  assert.equal(ageLabel("2022-12-29", "2026-12-28"), "3 anos");
  assert.equal(ageLabel("2022-12-28", "2026-12-28"), "4 anos");
});

test("mensagens usam só o primeiro nome", () => {
  assert.match(codeMessage("Marta Lima", "Ana Lima", "0482"), /^Olá, Marta! Ana já .*\*0482\*/);
  assert.doesNotMatch(callMessage("Marta Lima", "Ana Lima"), /Lima/);
});
