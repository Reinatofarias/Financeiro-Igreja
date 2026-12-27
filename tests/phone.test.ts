import assert from "node:assert/strict";
import { test } from "node:test";
import { formatPhone, whatsappUrl } from "../src/lib/phone.ts";

test("telefone: celular, fixo, com 55 e vazio", () => {
  assert.equal(formatPhone("81988881234"), "(81) 98888-1234");
  assert.equal(formatPhone("8133334444"), "(81) 3333-4444");
  assert.equal(formatPhone("5581988881234"), "(81) 98888-1234");
  assert.equal(formatPhone(null), "");
});

test("whatsapp: acrescenta o 55 só quando falta", () => {
  assert.equal(whatsappUrl("81988881234"), "https://wa.me/5581988881234");
  assert.equal(whatsappUrl("5581988881234", "Olá, Ana!"), "https://wa.me/5581988881234?text=Ol%C3%A1%2C%20Ana!");
  // DDD 55 (RS) tem 11 números e também precisa do código do país.
  assert.equal(whatsappUrl("55988881234"), "https://wa.me/5555988881234");
});
