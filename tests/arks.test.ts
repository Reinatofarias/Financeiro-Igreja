import assert from "node:assert/strict";
import { test } from "node:test";
import { absenceStreaks, lastMeetingDate, readVisitors, visitorMessage } from "../src/lib/arks.ts";

test("sugere o último dia de encontro", () => {
  // 28/12/2026 é segunda-feira
  assert.equal(lastMeetingDate("2026-12-28", 1), "2026-12-28");
  assert.equal(lastMeetingDate("2026-12-28", 4), "2026-12-24");
  assert.equal(lastMeetingDate("2026-12-28", 0), "2026-12-27");
  assert.equal(lastMeetingDate("2026-12-28", null), "2026-12-28");
});

test("conta só as faltas seguidas mais recentes", () => {
  const row = (meeting_id: string, person_id: string, present: boolean) => ({ meeting_id, person_id, present });
  const s = absenceStreaks(["c", "b", "a"], [
    row("a", "ana", false), row("b", "ana", true), row("c", "ana", false),
    row("a", "beto", true), row("b", "beto", false), row("c", "beto", false),
    row("c", "caio", true), row("b", "caio", false),
    row("b", "dora", false),
  ]);
  assert.equal(s.get("ana"), 1);
  assert.equal(s.get("beto"), 2);
  assert.equal(s.get("caio"), undefined);
  assert.equal(s.get("dora"), 1);
});

test("ignora linhas de visitante em branco e mantém as incompletas", () => {
  assert.deepEqual(readVisitors([" Vera ", "", ""], ["81 9", "", "819"]), [{ name: "Vera", phone: "81 9" }, { name: "", phone: "819" }]);
});

test("mensagem para o visitante usa o primeiro nome", () => {
  assert.equal(visitorMessage("Vera Lima", "Judá", "quinta-feira às 19:30"), "Olá, Vera! Foi muito bom ter você com a gente na arca Judá. Nosso encontro é quinta-feira às 19:30. Esperamos você de novo!");
  assert.doesNotMatch(visitorMessage("Vera", "Judá", ""), /Nosso encontro/);
});
