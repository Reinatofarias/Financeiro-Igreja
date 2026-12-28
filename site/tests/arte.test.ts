import assert from "node:assert/strict";
import { test } from "node:test";
import { textosDaArte } from "../src/lib/arte.ts";

test("a arte traz o dia da semana, o tema e as leituras do plano", () => {
  const t = textosDaArte(1, "https://exemplo.test/leitura");
  assert.equal(t.selo, "DIA 001");
  assert.equal(t.data, "sexta-feira, 1º de janeiro");
  assert.equal(t.tema, "Janeiro: Despertar para a voz de Deus");
  assert.deepEqual(t.leituras, ["Gênesis 1", "Jó 1", "Mateus 1"]);
  assert.ok(t.mensagem.endsWith("https://exemplo.test/leitura"));
  assert.equal(textosDaArte(365, "").temaCurto, "Dezembro: Uma vida de consagração e continuidade");
  assert.equal(textosDaArte(365, "").data, "sexta-feira, 31 de dezembro");
});
