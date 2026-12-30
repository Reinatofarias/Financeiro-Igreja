import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { dailyNoticeText, NOTICE_KINDS } from "../src/lib/notices.ts";

const n = { ref: "", label: "", extra: 0, total: 1 };

test("avisos da manhã: singular, plural e destino", () => {
  assert.deepEqual(dailyNoticeText({ ...n, kind: "escala_pendente", ref: "r1", label: "Adorai", total: 2 }), { title: "Escala de Adorai: falta resposta", body: "2 pessoas ainda não responderam. É daqui a 2 dias.", url: "/360/escalas/r1" });
  assert.equal(dailyNoticeText({ ...n, kind: "evento_vespera", ref: "e1", label: "Conferência", extra: 1 }).body, "1 pessoa inscrita. Toque para abrir a lista da porta.");
  assert.equal(dailyNoticeText({ ...n, kind: "arcas_semana", total: 2, extra: 6 }).body, "2 de 6 arcas não registraram encontro nos últimos 7 dias.");
  assert.equal(dailyNoticeText({ ...n, kind: "contas_vencer", total: 1, extra: 2 }).body, "1 vence hoje ou amanhã. 2 já venceram.");
  assert.equal(dailyNoticeText({ ...n, kind: "contas_vencer", total: 0, extra: 1 }).title, "Conta a pagar vencida");
});

test("a lista de avisos da tela é a mesma do banco", () => {
  const sql = readFileSync(new URL("../supabase/migrations/20261230000100_formacao_e_portal.sql", import.meta.url), "utf8");
  const kinds = [...sql.slice(sql.indexOf("check (kind in ('arca_antes")).split(";")[0].matchAll(/'([a-z_]+)'/g)].map((m) => m[1]);
  assert.deepEqual([...NOTICE_KINDS].sort(), kinds.sort());
});
