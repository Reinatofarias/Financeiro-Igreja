import assert from "node:assert/strict";
import test from "node:test";
import { formatGrade, parseGrade, portalMessage, youtubeId } from "../src/lib/courses.ts";

const voice = { name: "Igreja Teste", messages: {} };
test("acha o vídeo em qualquer endereço do YouTube", () => {
  const id = "dQw4w9WgXcQ";
  for (const u of [`https://www.youtube.com/watch?v=${id}&t=30s`, `https://youtu.be/${id}?si=abc`, `youtube.com/shorts/${id}`, `https://m.youtube.com/live/${id}`, ` https://www.youtube.com/embed/${id} `]) assert.equal(youtubeId(u), id, u);
  for (const u of ["", "https://vimeo.com/123", `https://exemplo.com/watch?v=${id}`, "https://youtu.be/curto", "https://www.youtube.com/@canal"]) assert.equal(youtubeId(u), null, u);
});

test("nota com vírgula, em branco ou inválida", () => {
  assert.equal(parseGrade("8,5"), 8.5);
  assert.equal(parseGrade(" 10 "), 10);
  assert.equal(parseGrade(""), null);
  assert.equal(parseGrade("dez"), undefined);
  assert.equal(parseGrade("-1"), undefined);
  assert.equal(formatGrade(8.5), "8,5");
});

test("a mensagem do portal leva só o primeiro nome e o link", () => {
  assert.match(portalMessage(voice, "Ana Souza", "Rota", "https://x/1"), /^Olá, Ana! [\s\S]*https:\/\/x\/1/);
});
