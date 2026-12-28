import { test } from "node:test";
import assert from "node:assert/strict";
import { parseStatement } from "../src/lib/import/parse.ts";
import { signedCents } from "../src/lib/import/bank-csv.ts";

// Formatos comuns de extrato de banco, com dados fictícios.
const read = (t: string) => parseStatement(t, "America/Fortaleza");
const nets = (t: string) => read(t).lines.map((l) => l.net_cents);

test("valores com sinal de todo jeito", () => {
  assert.equal(signedCents("- R$ 1.234,56", ","), -123456);
  assert.equal(signedCents("R$ 10,00", ","), 1000);
  assert.equal(signedCents("10,00-", ","), -1000);
  assert.equal(signedCents("(10,00)", ","), -1000);
  assert.equal(signedCents("10,00 D", ","), -1000);
  assert.equal(signedCents("10,00 C", ","), 1000);
  assert.equal(signedCents("−5.50", "."), -550);
});

test("vírgula como separador e ponto decimal", () => {
  const s = read(`Data,Valor,Identificador,Descrição
01/12/2026,150.00,aa-1,Transferência recebida pelo Pix - Pessoa Um
02/12/2026,-89.9,aa-2,Pagamento de boleto - Energia`);
  assert.equal(s.source, "csv");
  assert.deepEqual(s.lines.map((l) => l.net_cents), [15000, -8990]);
  assert.equal(s.lines[0].posted_date, "2026-12-01");
  assert.equal(s.lines[0].payment_method, "pix");
  assert.deepEqual(s.warnings, []);
});

test("cabeçalho depois dos dados da conta, com histórico, descrição e saldo que fecha", () => {
  const s = read(`Extrato Conta Corrente
Conta ;123
Período ;01/12/2026 a 31/12/2026

Data Lançamento;Histórico;Descrição;Valor;Saldo
03/12/2026;Pix enviado;Fornecedor Um;-50,00;1.050,00
01/12/2026;Pix recebido;Pessoa Um;1.000,00;1.100,00`);
  assert.deepEqual(s.lines.map((l) => l.net_cents), [-5000, 100000]);
  assert.equal(s.lines[0].description, "Pix enviado · Fornecedor Um");
  assert.equal(s.opening_balance_cents, 10000);
  assert.equal(s.closing_balance_cents, 105000);
});

test("saldo que não fecha não é usado", () => {
  assert.equal(read("Data;Histórico;Valor;Saldo\n01/12/2026;A;10,00;10,00\n02/12/2026;B;10,00;99,00").closing_balance_cents, null);
});

test("crédito e débito em colunas separadas, sem contar saldo anterior e total", () => {
  assert.deepEqual(nets(`Data;Histórico;Docto.;Crédito (R$);Débito (R$);Saldo (R$)
30/11/2026;SALDO ANTERIOR;;;;500,00
01/12/2026;PIX RECEBIDO;111;1.200,00;;1.700,00
02/12/2026;CONTA DE AGUA;112;;80,50;1.619,50
Total;;;1.200,00;80,50;`), [120000, -8050]);
});

test("coluna que diz se é débito ou crédito", () => {
  assert.deepEqual(nets(`"Data_Mov";"Nr_Doc";"Historico";"Valor";"Deb_Cred"
"20261201";"000001";"PIX";"30.00";"C"
"20261202";"000002";"TARIFA";"12.50";"D"`), [3000, -1250]);
  assert.deepEqual(nets(`"Data","Lançamento","Detalhes","N° documento","Valor","Tipo Lançamento"
"01/12/2026","Pix - Recebido","Pessoa Um","1","100,00","Entrada"
"02/12/2026","Pagamento","Loja","2","-40,00","Saída"
"02/12/2026","Saldo do dia","","","60,00",""`), [10000, -4000]);
});

test("importar de novo dá os mesmos ids, e movimentos iguais no mesmo dia não se confundem", () => {
  const t = "Data;Descrição;Valor\n01/12/2026;Pix Pessoa;10,00\n01/12/2026;Pix Pessoa;10,00\n";
  const ids = read(t).lines.map((l) => l.external_id);
  assert.equal(new Set(ids).size, 2);
  assert.deepEqual(read(t + "02/12/2026;Outro;5,00\n").lines.slice(0, 2).map((l) => l.external_id), ids);
  assert.ok(ids.every((i) => i.length <= 120));
});

test("avisa quando não dá para saber o que é saída ou quando pula linha", () => {
  assert.match(read("Data;Descrição;Valor\n01/12/2026;A;10,00\n02/12/2026;B;20,00").warnings.join(), /tudo entrou como entrada/);
  assert.match(read("Data;Descrição;Valor\n01/12/2026;A;-10,00\n;continua;20,00").warnings.join(), /1 linha sem data ou sem valor ficou de fora/);
});

test("recusa o que não dá para ler com segurança", () => {
  assert.throws(() => read("date,title,amount\n2026-12-01,Mercado,50.00"), /fatura do cartão/);
  assert.throws(() => read("Data,Descrição,Valor\n01/12/2026,Pix,10,00"), /mais colunas/);
  assert.throws(() => read("Data;Descrição;Valor\n31/02/2026;Pix;10,00"), /Data inválida/);
  assert.throws(() => read("PK\u0003\u0004abc"), /planilha do Excel/);
  assert.throws(() => read("a;b;c\n1;2;3"), /Formato não reconhecido/);
});
