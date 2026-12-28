"use client";
import Link from "next/link";
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from "react";
import { anoDoPlano, buscarLeituras, diaDoPlano, LEITURAS, MESES, type Leitura } from "@/lib/leitura";
import { Icone } from "./icones";

// Cada ano começa com as marcações zeradas. O nome é o mesmo do site anterior, para não perder as de 2026.
const chave = () => `leituras_proclamai_${anoDoPlano(new Date())}`;
let memoria: string | null = null;
const ouvintes = new Set<() => void>();
const assinar = (f: () => void) => {
  ouvintes.add(f);
  window.addEventListener("storage", f);
  return () => { ouvintes.delete(f); window.removeEventListener("storage", f); };
};
const ler = () => { try { return localStorage.getItem(chave()) ?? "{}"; } catch { return memoria ?? "{}"; } };

function useLidos() {
  const texto = useSyncExternalStore(assinar, ler, () => "{}");
  const lidos = useMemo<Record<string, boolean>>(() => { try { return JSON.parse(texto) ?? {}; } catch { return {}; } }, [texto]);
  const marcar = (id: number) => {
    const novo = JSON.stringify({ ...lidos, [id]: !lidos[id] });
    try { localStorage.setItem(chave(), novo); } catch { memoria = novo; }
    ouvintes.forEach((f) => f());
  };
  return { lidos, marcar };
}

const semAssinatura = () => () => {};
/** Dia de hoje no plano; undefined enquanto a página ainda não abriu no aparelho. */
const useHoje = () => useSyncExternalStore<number | null | undefined>(semAssinatura, () => diaDoPlano(new Date()), () => undefined);

function Marcar({ l, lido, marcar }: { l: Leitura; lido: boolean; marcar: (id: number) => void }) {
  return (
    <button type="button" className="marcar" role="checkbox" aria-checked={lido} aria-label={`Dia ${l.id} lido`} onClick={() => marcar(l.id)}>
      <Icone nome="certo" tam={18} />
    </button>
  );
}

export function LeituraDeHoje({ comLink = false }: { comLink?: boolean }) {
  const hoje = useHoje();
  const { lidos, marcar } = useLidos();
  if (hoje === null)
    return (
      <div className="hoje">
        <p className="hoje-dia">Plano concluído</p>
        <p>O plano do novo ano ainda não foi publicado. O anterior continua aqui para quem quiser terminar.</p>
        {comLink && <Link className="botao claro" href="/leitura#leitura">Abrir o plano</Link>}
      </div>
    );
  const l = hoje ? LEITURAS[hoje - 1] : undefined;
  return (
    <div className="hoje" aria-busy={!l}>
      <p className="hoje-dia">{l ? `Dia ${l.id}, ${Number(l.data.slice(0, 2))} de ${MESES[l.mes].toLowerCase()}` : "Leitura de hoje"}</p>
      <dl>
        <div><dt>Antigo Testamento</dt><dd>{l?.at ?? "\u00a0"}</dd></div>
        <div><dt>Novo Testamento</dt><dd>{l?.nt ?? "\u00a0"}</dd></div>
        <div><dt>Sabedoria</dt><dd>{l?.sab ?? "\u00a0"}</dd></div>
      </dl>
      <div className="acoes">
        {l && <button type="button" className="botao claro" aria-pressed={!!lidos[l.id]} onClick={() => marcar(l.id)}>{lidos[l.id] ? <><Icone nome="certo" tam={18} /> Lido hoje</> : "Marcar como lido"}</button>}
        {comLink && <Link className="botao contorno" href="/leitura#leitura">Ver o plano do ano</Link>}
      </div>
    </div>
  );
}

export function PlanoDeLeitura() {
  const hoje = useHoje();
  const { lidos, marcar } = useLidos();
  const [busca, setBusca] = useState("");
  const [escolhido, setEscolhido] = useState<number | null>(null);
  const mes = escolhido ?? (hoje ? LEITURAS[hoje - 1].mes : 0);
  const faixa = useRef<HTMLDivElement>(null);
  // Traz o mês escolhido para a parte visível da faixa, sem mexer na rolagem da página.
  useEffect(() => {
    const f = faixa.current;
    const b = f?.children[mes] as HTMLElement | undefined;
    if (f && b) f.scrollLeft = b.offsetLeft - f.offsetLeft - (f.clientWidth - b.offsetWidth) / 2;
  }, [mes]);
  const buscando = busca.trim() !== "";
  const lista = buscando ? buscarLeituras(busca) : LEITURAS.filter((l) => l.mes === mes);
  const total = LEITURAS.filter((l) => lidos[l.id]).length;

  return (
    <div className="plano">
      <div className="plano-progresso">
        <p><strong>{total}</strong> de {LEITURAS.length} dias lidos</p>
        <progress max={LEITURAS.length} value={total} aria-label="Progresso no plano" />
        <small>Suas marcações ficam salvas neste aparelho.</small>
      </div>
      <label className="busca">
        <Icone nome="busca" />
        <span className="so-leitor">Pesquisar mês, data ou livro</span>
        <input type="search" value={busca} onChange={(e) => setBusca(e.target.value)} placeholder="Pesquisar mês, data ou livro" />
      </label>
      {!buscando && (
        <div className="meses" ref={faixa} role="group" aria-label="Mês">
          {MESES.map((m, i) => <button key={m} type="button" aria-pressed={i === mes} onClick={() => setEscolhido(i)}>{m}</button>)}
        </div>
      )}
      {lista.length === 0 ? (
        <p className="vazio">Nenhuma leitura encontrada para “{busca}”. Tente o nome do livro, como “Salmo” ou “João”.</p>
      ) : (
        <table>
          <thead><tr><th>Lido</th><th>Dia</th><th>Antigo Testamento</th><th>Novo Testamento</th><th>Sabedoria</th></tr></thead>
          <tbody>
            {lista.map((l) => (
              <tr key={l.id} data-lido={!!lidos[l.id]} data-hoje={l.id === hoje}>
                <td><Marcar l={l} lido={!!lidos[l.id]} marcar={marcar} /></td>
                <th scope="row">Dia {l.id}<small>{l.id === hoje ? "Hoje" : l.data}</small></th>
                <td data-rotulo="Antigo Testamento">{l.at}</td>
                <td data-rotulo="Novo Testamento">{l.nt}</td>
                <td data-rotulo="Sabedoria">{l.sab}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}
