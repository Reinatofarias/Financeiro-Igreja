"use client";

import { useState, useTransition } from "react";
import { importPeople, type LineStatus } from "./actions";
import { KIND_LABEL } from "../../labels";
import { Badge, buttonStyles, ButtonLink, Card, Field, Input, Notice, Select, Textarea } from "@/components/ui";
import { toCsv } from "@/lib/csv";
import { decodeStatement } from "@/lib/import/parse";
import { IMPORT_HEADER, parsePeople, PeopleSheetError, type ImportRow } from "@/lib/people-import";
import { formatPhone } from "@/lib/phone";

type Group = { id: string; name: string };
type Line = ImportRow & LineStatus;
const TONE = { nova: "good", repetida: "neutral", problema: "bad" } as const;
const LABEL = { nova: "Nova", repetida: "Repetida", problema: "Corrigir" } as const;
const SHOWN = 100;
const people = (n: number) => (n === 1 ? "1 pessoa" : `${n} pessoas`);

export function ImportPeople({ sectors, arks }: { sectors: Group[]; arks: Group[] }) {
  const [text, setText] = useState("");
  const [file, setFile] = useState("");
  const [kind, setKind] = useState("membro");
  const [lines, setLines] = useState<Line[] | null>(null);
  const [consent, setConsent] = useState(false);
  const [error, setError] = useState("");
  const [saved, setSaved] = useState<number | null>(null);
  const [pending, start] = useTransition();
  const count = (s: LineStatus["status"]) => (lines ?? []).filter((l) => l.status === s).length;

  const check = () => start(async () => {
    setError("");
    try {
      const rows = parsePeople(text, { sectors, arks }, kind, new Date().getFullYear());
      const r = await importPeople(rows.map((x) => x.person), false, false);
      if (!r.ok) return setError(r.message);
      setLines(rows.map((x, i) => ({ ...x, ...r.lines[i] })));
      setConsent(false);
    } catch (e) {
      setError(e instanceof PeopleSheetError ? e.message : "Não foi possível conferir agora. Tente de novo.");
    }
  });
  const save = () => start(async () => {
    setError("");
    try {
      const r = await importPeople(lines!.filter((l) => l.status === "nova").map((l) => l.person), consent, true);
      if (!r.ok) return setError(r.message);
      setSaved(r.lines.filter((l) => l.status === "nova").length);
    } catch {
      setError("A conexão caiu. Confira de novo a planilha: quem já entrou aparece como repetida.");
    }
  });
  const model = () => {
    const url = URL.createObjectURL(new Blob([toCsv(IMPORT_HEADER, [["Maria Exemplo", "(81) 98888-1234", "maria@exemplo.com", "10/05/1990", "Membro", sectors[0]?.name, arks[0]?.name, "", ""]])], { type: "text/csv;charset=utf-8" }));
    Object.assign(document.createElement("a"), { href: url, download: "modelo-pessoas.csv" }).click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };

  if (saved !== null) {
    return (
      <Card title={saved === 1 ? "1 pessoa cadastrada" : `${saved} pessoas cadastradas`}>
        <div role="status" className="flex flex-wrap gap-2">
          <ButtonLink href="/360/pessoas">Ver pessoas</ButtonLink>
          <button type="button" className={buttonStyles.secondary} onClick={() => { setSaved(null); setLines(null); setText(""); setFile(""); }}>Importar outra planilha</button>
        </div>
      </Card>
    );
  }
  if (lines) {
    const fresh = count("nova");
    const order = { problema: 0, nova: 1, repetida: 2 };
    const sorted = [...lines].sort((a, b) => order[a.status] - order[b.status] || a.line - b.line);
    return (
      <div className="space-y-5">
        <Card title="Confira antes de salvar">
          <p className="flex flex-wrap gap-2">
            <Badge tone="good">{fresh === 1 ? "1 nova" : `${fresh} novas`}</Badge>
            {count("repetida") > 0 && <Badge>{count("repetida") === 1 ? "1 repetida" : `${count("repetida")} repetidas`}</Badge>}
            {count("problema") > 0 && <Badge tone="bad">{count("problema")} para corrigir</Badge>}
          </p>
          <p className="mt-3 text-sm text-muted">Só as novas entram. {count("problema") > 0 && "Para as que precisam de correção, arrume na planilha e confira de novo, ou siga sem elas."}</p>
          {fresh > 0 && (
            <label className="mt-4 flex cursor-pointer items-start gap-3 text-sm">
              <input type="checkbox" checked={consent} onChange={(e) => setConsent(e.target.checked)} className="mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]" />
              <span>Confirmo que estas pessoas autorizaram a igreja a guardar estes dados.</span>
            </label>
          )}
          {error && <p role="alert" className="mt-3 text-sm text-expense">{error}</p>}
          <div className="mt-4 flex flex-wrap gap-2">
            {fresh > 0 && <button type="button" className={buttonStyles.primary} disabled={pending || !consent} onClick={save}>{pending ? "Salvando…" : `Cadastrar ${people(fresh)}`}</button>}
            <button type="button" className={buttonStyles.secondary} disabled={pending} onClick={() => { setLines(null); setError(""); }}>Voltar e corrigir</button>
          </div>
        </Card>
        <ul className="divide-y divide-line rounded-xl border border-line bg-surface">
          {sorted.slice(0, SHOWN).map((l) => (
            <li key={l.line} className="flex items-start gap-3 px-4 py-3">
              <div className="min-w-0 flex-1">
                <p className="break-words font-medium">{l.person.name || "Sem nome"}</p>
                <p className="break-words text-xs text-muted">
                  {[`Pessoa ${l.line} da lista`, formatPhone(l.person.phone), l.person.email, KIND_LABEL[l.person.kind as keyof typeof KIND_LABEL], sectors.find((s) => s.id === l.person.sector)?.name, arks.find((a) => a.id === l.person.ark)?.name].filter(Boolean).join(" · ")}
                </p>
                {[l.reason, ...l.warnings].filter(Boolean).map((w) => <p key={w} className={`text-xs ${l.status === "problema" ? "text-expense" : "text-warn"}`}>{w}</p>)}
              </div>
              <Badge tone={TONE[l.status]}>{LABEL[l.status]}</Badge>
            </li>
          ))}
        </ul>
        {sorted.length > SHOWN && <p className="text-sm text-muted">E mais {people(sorted.length - SHOWN)}.</p>}
      </div>
    );
  }
  return (
    <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <Card title="A planilha">
        <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); check(); }}>
          <Field label="Arquivo CSV" htmlFor="sheet" hint={file ? `${file} carregado.` : "No Excel ou no Google Planilhas, salve ou baixe como CSV."}>
            <Input id="sheet" type="file" accept=".csv,.txt,text/csv" className="py-1.5" onChange={async (e) => {
              const f = e.target.files?.[0];
              if (!f) return;
              setError("");
              if (f.size > 2_000_000) return setError("Arquivo grande demais (máximo 2 MB).");
              setText(decodeStatement(new Uint8Array(await f.arrayBuffer())));
              setFile(f.name);
            }} />
          </Field>
          <Field label="Ou cole aqui as células" htmlFor="cells" hint="Copie na planilha, com a linha dos títulos junto.">
            <Textarea id="cells" rows={6} value={file ? "" : text} placeholder={"Nome\tWhatsApp\tNascimento"} onChange={(e) => { setFile(""); setText(e.target.value); }} />
          </Field>
          <Field label="Quando a planilha não disser o tipo, é" htmlFor="kind">
            <Select id="kind" value={kind} onChange={(e) => setKind(e.target.value)}>{Object.entries(KIND_LABEL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</Select>
          </Field>
          {error && <p role="alert" className="text-sm text-expense">{error}</p>}
          <button className={buttonStyles.primary} disabled={pending || !text.trim()}>{pending ? "Conferindo…" : "Conferir"}</button>
        </form>
      </Card>
      <Card title="Como preparar">
        <div className="space-y-3 text-sm text-muted">
          <p>Uma pessoa por linha e os títulos na primeira linha. Só o <strong className="text-ink">Nome</strong> é obrigatório.</p>
          <p>Também leio: {IMPORT_HEADER.slice(1).join(", ")}.</p>
          <p>Criança com menos de 12 anos precisa do responsável.</p>
          <button type="button" className={buttonStyles.secondary} onClick={model}>Baixar modelo</button>
          <Notice tone="info">Quem entrar como Visitante aparece em Visitantes, esperando o primeiro contato.</Notice>
        </div>
      </Card>
    </div>
  );
}
