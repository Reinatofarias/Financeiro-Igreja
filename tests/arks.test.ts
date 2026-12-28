import assert from "node:assert/strict";
import { test } from "node:test";
import { arkAlerts, absenceStreaks, inviteDay, lastMeetingDate, readVisitors, reminderText, visitorMessage } from "../src/lib/arks.ts";

const voice = { name: "Igreja Teste", messages: {} };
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
  assert.equal(visitorMessage(voice, "Vera Lima", "Judá", "quinta-feira às 19:30"), "Olá, Vera! Foi muito bom ter você com a gente na arca Judá. Nosso encontro é quinta-feira às 19:30. Esperamos você de novo!");
  assert.doesNotMatch(visitorMessage(voice, "Vera", "Judá", ""), /Nosso encontro/);
});

test("convida no dia do encontro, ou na véspera quando é de manhã", () => {
  // 28/12/2026 é segunda-feira
  assert.equal(inviteDay("2026-12-28", 1, "19:30:00"), "hoje");
  assert.equal(inviteDay("2026-12-28", 1, null), "hoje");
  assert.equal(inviteDay("2026-12-28", 1, "09:00:00"), null);
  assert.equal(inviteDay("2026-12-27", 1, "09:00:00"), "amanhã");
  assert.equal(inviteDay("2026-12-28", null, null), null);
});

test("o lembrete leva só quantidades e abre a tela certa", () => {
  const base = { ark_name: "Monte Sinai", ark_slug: "sinai", starts_at: "19:30:00", tomorrow: false, visitors: 0, prayers: 0, registered: true };
  assert.deepEqual(reminderText({ ...base, kind: "antes", visitors: 1, prayers: 2 }), { title: "Hoje tem arca Monte Sinai, às 19:30", body: "Chame 1 visitante pelo WhatsApp. Há 2 pedidos de oração em aberto.", url: "/360/arcas/sinai" });
  assert.equal(reminderText({ ...base, kind: "depois", registered: false }).url, "/360/arcas/sinai/encontros/novo");
  assert.match(reminderText({ ...base, kind: "depois", visitors: 3 }).body, /^3 visitantes vieram à arca Monte Sinai ontem/);
});

test("arca em dia não chama a atenção", () => {
  assert.deepEqual(arkAlerts({ today: "2026-12-28", last: "2026-12-14", leader: true, missing: 0, prayers: 0 }), []);
});
test("arca parada, sem líder e com gente faltando aparece", () => {
  const texts = arkAlerts({ today: "2026-12-28", last: "2026-12-07", leader: false, missing: 1, prayers: 2 }).map((a) => a.text);
  assert.deepEqual(texts, ["Sem líder", "Sem encontro registrado há 21 dias", "1 pessoa faltando", "2 pedidos de oração"]);
  assert.equal(arkAlerts({ today: "2026-12-28", leader: true, missing: 0, prayers: 0 })[0].text, "Nenhum encontro registrado");
});
