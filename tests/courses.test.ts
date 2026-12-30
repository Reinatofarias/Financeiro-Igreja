import assert from "node:assert/strict";
import test from "node:test";
import { answerMessage, checkFile, fileTitle, formatGrade, parseGrade, portalMessage, youtubeId } from "../src/lib/courses.ts";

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

test("a aula aceita PDF e áudio de até 50 MB", () => {
  assert.deepEqual(checkFile("Apostila 1.PDF", 10), { ext: "pdf", type: "application/pdf" });
  assert.deepEqual(checkFile("aula.m4a", 50 * 1024 * 1024), { ext: "m4a", type: "audio/mp4" });
  for (const [name, size] of [["aula.docx", 10], ["pdf", 10], ["aula.pdf", 0], ["aula.mp3", 50 * 1024 * 1024 + 1]] as const) assert.ok("problem" in checkFile(name, size), name);
  assert.equal(fileTitle("Apostila_da_aula 1.pdf"), "Apostila da aula 1");
  assert.equal(fileTitle(".pdf"), "Arquivo");
});

test("o aviso de resposta leva a aula e o link", () => {
  assert.match(answerMessage(voice, "Ana Souza", "Oração", "https://x/1/2"), /^Olá, Ana! [\s\S]*"Oração": https:\/\/x\/1\/2$/);
});
