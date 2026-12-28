import assert from "node:assert/strict";
import { test } from "node:test";
import { inflateSync } from "node:zlib";
import { formatDocument, toCsv } from "../src/lib/events.ts";
import { qrPng } from "../src/lib/qr-png.ts";
import { ticketEmail } from "../src/lib/ticket-email.ts";

const event = { slug: "x", title: "Retiro <b>", description: null, location: "Rua A", starts_at: "2027-01-16T22:00:00Z", ends_at: null, registration: true, cancelled: false, started: false, over: false, left: null };

test("e-mail do ingresso traz um código por pessoa e não aceita HTML no nome", () => {
  const tickets = ["Ana <script>", "Bia Lima"].map((name, i) => ({ id: `${i}`, token: `t${i}`, name, people: 1, arrived: false }));
  const m = ticketEmail({ event, emailed: false, tickets }, "g", "https://x.test/360", { name: "Igreja & Teste", color: "#113355", logo: "/360/api/logo?v=1" });
  assert.ok(m.html.includes("https://x.test/360/api/logo") && m.html.includes("background:#113355") && !m.html.includes("Igreja & Teste"));
  assert.ok(m.html.includes("cid:qr-0") && m.html.includes("cid:qr-1") && !m.html.includes("<script>") && !m.html.includes("Retiro <b>"));
  assert.ok(m.text.includes("https://x.test/360/ingresso/t1") && m.html.includes("/ingresso/g"));
  assert.match(m.subject, /^Seus ingressos/);
});

test("QR code em PNG", () => {
  const png = qrPng("https://x.test", 4);
  assert.equal(png.subarray(1, 4).toString(), "PNG");
  const width = png.readUInt32BE(16);
  const at = png.indexOf("IDAT");
  const raw = inflateSync(png.subarray(at + 4, at + 4 + png.readUInt32BE(at - 4)));
  assert.equal(raw.length, (Math.ceil(width / 8) + 1) * width);
});

test("documento e lista", () => {
  assert.equal(formatDocument("cpf", "52998224725"), "529.982.247-25");
  assert.equal(formatDocument("cpf", "•••725"), "•••725");
  assert.equal(toCsv([["=1+1", 'a"b']]), '\uFEFF"\'=1+1";"a""b"');
});
