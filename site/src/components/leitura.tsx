"use client";
import Link from "next/link";
import { useEffect, useMemo, useRef, useState, useSyncExternalStore } from "react";
import { TEMAS } from "@/lib/despertamento";
import { buscarLeituras, diaDoPlano, leituraDoDia, LEITURAS, MESES } from "@/lib/leitura";
import { PLANO_ANO, SEQUENCIAS } from "@/lib/plano";
import { Icone } from "./icones";

const memoria: Record<string, string> = {};
const ouvintes = new Set<() => void>();
const assinar = (f: () => void) => {
  ouvintes.add(f);
  window.addEventListener("storage", f);
  return () => { ouvintes.delete(f); window.removeEventListener("storage", f); };
};
const ler = (chave: string) => { try { return localStorage.getItem(chave) ?? "{}"; } catch { return memoria[chave] ?? "{}"; } };

/** Leituras marcadas no aparelho. Cada ano tem as suas; o nome é o mesmo do site anterior, para não perder as de 2026. */
function useLidos(ano: number) {
  const chave = `leituras_proclamai_${ano}`;
  const texto = useSyncExternalStore(assinar, () => ler(chave), () => "{}");
  const lidos = useMemo<Record<string, boolean>>(() => { try { return JSON.parse(texto) ?? {}; } catch { return {}; } }, [texto]);
  const marcar = (id: number) => {
    const novo = JSON.stringify({ ...lidos, [id]: !lidos[id] });
    try { localStorage.setItem(chave, novo); } catch { memoria[chave] = novo; }
    ouvintes.forEach((f) => f());
  };
  return { lidos, marcar };
}

// Quem deixa a página aberta de um dia para o outro vê a leitura nova ao voltar para ela.
const aoVoltar = (f: () => void) => {
  document.addEventListener("visibilitychange", f);
  return () => document.removeEventListener("visibilitychange", f);
};
/** Dia de hoje no plano; undefined enquanto a página ainda não abriu no aparelho. */
export const useHoje = () => useSyncExternalStore<number | null | undefined>(aoVoltar, () => diaDoPlano(new Date()), () => undefined);

function Marcar({ id, lido, marcar }: { id: number; lido: boolean; marcar: (id: number) => void }) {
  return (
    <button type="button" className="marcar" role="checkbox" aria-checked={lido} aria-label={`Dia ${id} lido`} onClick={() => marcar(id)}>
      <Icone nome="certo" tam={18} />
    </button>
  );
}

export function TemaDeHoje() {
  const hoje = useHoje();
  if (hoje === null) return null;
  const l = hoje === undefined ? undefined : leituraDoDia(hoje);
  const mes = l && MESES[l.tema.mes].toLowerCase();
  return (
    <div className="tema" aria-busy={!l}>
      <p className="tema-rotulo">{l ? (l.temaComecou ? `Tema de ${mes}` : `Tema de ${mes} de ${PLANO_ANO}`) : "\u00a0"}</p>
      <p className="tema-mes">{l ? `Despertar para ${l.tema.tema}` : "\u00a0"}</p>
      <p>{l ? `Semana ${l.tema.semana}: ${l.tema.frase}` : "\u00a0"}</p>
    </div>
  );
}

export function LeituraDeHoje({ comLink = false }: { comLink?: boolean }) {
  const hoje = useHoje();
  const l = hoje === undefined || hoje === null ? undefined : leituraDoDia(hoje);
  const { lidos, marcar } = useLidos(l?.ano ?? PLANO_ANO);
  if (hoje === null)
    return (
      <div className="hoje">
        <p className="hoje-dia">Plano {PLANO_ANO} concluído</p>
        <p>O plano do novo ano ainda não foi publicado. O de {PLANO_ANO} continua aqui para quem quiser terminar.</p>
        {comLink && <Link className="botao claro" href="/leitura">Abrir o plano</Link>}
      </div>
    );
  const partes = l?.partes ?? SEQUENCIAS.map((nome) => ({ nome, trecho: "\u00a0" }));
  return (
    <div className="hoje" aria-busy={!l}>
      <p className="hoje-dia">{l?.titulo ?? "Leitura de hoje"}</p>
      <dl>{partes.map((p) => <div key={p.nome}><dt>{p.nome}</dt><dd>{p.trecho}</dd></div>)}</dl>
      <div className="acoes">
        {l && <button type="button" className="botao claro" aria-pressed={!!lidos[l.id]} onClick={() => marcar(l.id)}>{lidos[l.id] ? <><Icone nome="certo" tam={18} /> Lido hoje</> : "Marcar como lido"}</button>}
        {comLink && <Link className="botao contorno" href="/leitura">Ver o plano do ano</Link>}
      </div>
    </div>
  );
}

export function PlanoDeLeitura() {
  const hoje = useHoje();
  const { lidos, marcar } = useLidos(PLANO_ANO);
  const [busca, setBusca] = useState("");
  const [escolhido, setEscolhido] = useState<number | null>(null);
  const mes = escolhido ?? (hoje && hoje > 0 ? LEITURAS[hoje - 1].mes : 0);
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
      {!buscando && <div className="plano-mes"><h3>{MESES[mes]}</h3><p>Despertar para {TEMAS[mes].tema}</p></div>}
      {lista.length === 0 ? (
        <p className="vazio">Nenhuma leitura encontrada para “{busca}”. Tente o nome do livro, como “Salmo” ou “João”.</p>
      ) : (
        <table>
          <thead><tr><th>Lido</th><th>Dia</th>{SEQUENCIAS.map((s) => <th key={s}>{s}</th>)}</tr></thead>
          <tbody>
            {lista.map((l) => (
              <tr key={l.id} data-lido={!!lidos[l.id]} data-hoje={l.id === hoje}>
                <td><Marcar id={l.id} lido={!!lidos[l.id]} marcar={marcar} /></td>
                <th scope="row">Dia {l.id}<small>{l.id === hoje ? "Hoje" : l.data}</small></th>
                {l.trechos.map((t, i) => <td key={SEQUENCIAS[i]} data-rotulo={SEQUENCIAS[i]} data-vazio={!t}>{t || <span aria-label="Sem leitura">—</span>}</td>)}
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </div>
  );
}
