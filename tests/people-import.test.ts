import assert from "node:assert/strict";
import { test } from "node:test";
import { birthToIso, parsePeople } from "../src/lib/people-import.ts";

const groups = { sectors: [{ id: "s1", name: "Adorai" }], arks: [{ id: "a1", name: "Arca Éfeso" }] };
const read = (text: string) => parsePeople(text, groups, "membro", 2027);

test("planilha: CSV do Excel, com ponto e vírgula e título antes do cabeçalho", () => {
  const [r] = read("\uFEFFLista da igreja;;;\r\nNome;WhatsApp;Data de Nascimento;Tipo;Setor;Arca\r\n\"Souza; Ana\";(81) 98888-1234;5/3/1990;Visitante;adorai;Efeso\r\n;;;;;\r\n");
  assert.deepEqual(r.person, { name: "Souza; Ana", phone: "81988881234", email: "", birth: "1990-03-05", kind: "visitante", guardian_name: "", guardian_phone: "", sector: "s1", ark: "a1" });
  assert.deepEqual(r.warnings, []);
});

test("planilha: células coladas, colunas do responsável e grupo que não existe", () => {
  const [r, s] = read("Nome completo\tTelefone\tResponsável\tTelefone do responsável\tSetor\nBia\t\tMarta\t81 97777-0000\tCozinha\nCaio\t81999990000\t\t\t");
  assert.equal(r.person.guardian_name, "Marta");
  assert.equal(r.person.guardian_phone, "81977770000");
  assert.equal(r.person.phone, "");
  assert.match(r.warnings[0], /Cozinha/);
  assert.equal(s.person.kind, "membro");
});

test("planilha: só a coluna de nomes e arquivo com vírgula", () => {
  assert.deepEqual(read("Nome\nAna\nBeto").map((x) => x.person.name), ["Ana", "Beto"]);
  assert.equal(read("nome,email\nAna,ANA@X.COM")[0].person.email, "ana@x.com");
});

test("planilha: recusa o que não dá para ler, com explicação", () => {
  assert.throws(() => read("PK\u0003\u0004xx"), /Excel/);
  assert.throws(() => read("Ana;819\nBeto;818"), /coluna Nome/);
  assert.throws(() => read("Nome;Telefone\n"), /só tem os títulos/);
  assert.throws(() => read(`Nome\n${"Ana\n".repeat(1001)}`), /1\.001/);
});

test("nascimento: formatos comuns e século de dois dígitos", () => {
  assert.equal(birthToIso("10/5/90", 2027), "1990-05-10");
  assert.equal(birthToIso("01-02-15", 2027), "2015-02-01");
  assert.equal(birthToIso("1990-05-10 00:00:00", 2027), "1990-05-10");
  assert.equal(birthToIso("maio", 2027), "maio");
});
