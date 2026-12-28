"use client";
import Link from "next/link";
import { useSyncExternalStore } from "react";
import { ETAPAS, semanaDoAno, TEMA_ANO, TEMAS } from "@/lib/despertamento";
import { MESES } from "@/lib/leitura";

const semAssinatura = () => () => {};
/** Semana de hoje no ano temático; undefined enquanto a página ainda não abriu no aparelho. */
const useSemana = () => useSyncExternalStore<number | undefined>(semAssinatura, () => semanaDoAno(new Date()), () => undefined);

export function TemaDaSemana({ comLink = false }: { comLink?: boolean }) {
  const agora = useSemana();
  const fim = TEMAS.length * 4;
  const s = Math.min(Math.max(agora ?? 0, 0), fim - 1);
  const mes = Math.floor(s / 4);
  const rotulo = agora === undefined ? "\u00a0" : agora < 0 ? `Começa em janeiro de ${TEMA_ANO}` : agora >= fim ? `Encerramento de ${TEMA_ANO}` : `Tema desta semana, ${MESES[mes].toLowerCase()}`;
  return (
    <div className="tema" aria-busy={agora === undefined}>
      <p className="tema-rotulo">{rotulo}</p>
      <p className="tema-semana">{agora === undefined ? "\u00a0" : TEMAS[mes].semanas[s % 4]}</p>
      <p>{agora === undefined ? "\u00a0" : `Despertar para ${TEMAS[mes].tema}`}</p>
      {comLink && <Link className="elo" href="/leitura">Veja os temas de {TEMA_ANO}</Link>}
    </div>
  );
}

export function Jornada() {
  const agora = useSemana();
  return (
    <div id="temas" className="jornada">
      {ETAPAS.map((e, i) => (
        <section key={e.nome} className="etapa" aria-labelledby={`etapa-${i}`}>
          <div className="largura">
            <div className="etapa-titulo">
              <h2 id={`etapa-${i}`}>{e.nome}</h2>
              <p><strong>{e.periodo}</strong></p>
              <p>{e.texto}</p>
            </div>
            <div className="etapa-meses">
              {TEMAS.slice(i * 3, i * 3 + 3).map((t, j) => {
                const mes = i * 3 + j;
                return (
                  <article key={t.tema}>
                    <p className="etapa-mes">{MESES[mes]}</p>
                    <h3><span>Despertar para</span> {t.tema}</h3>
                    <ol>
                      {t.semanas.map((s, k) => {
                        const atual = agora === mes * 4 + k;
                        return <li key={s} aria-current={atual ? "date" : undefined}><span>{atual ? "Esta semana" : `Semana ${k + 1}`}</span>{s}</li>;
                      })}
                    </ol>
                  </article>
                );
              })}
            </div>
          </div>
        </section>
      ))}
    </div>
  );
}
