import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { REDES, SETORES } from "@/lib/conteudo";
import { buscarCursos } from "@/lib/cursos";

export const metadata: Metadata = { title: "Ensinai", description: "Cursos bíblicos da Comunidade Proclamai, com aulas em vídeo para estudar no celular." };
export const revalidate = 300;

export default async function Ensinai() {
  const cursos = await buscarCursos();
  return (
    <>
      <Abertura titulo="Ensinai" foto="/fotos/missao.webp" foco="50% 40%"><p>{SETORES.find((s) => s.id === "ensinai")!.texto}</p></Abertura>
      <section className="secao">
        <div className="largura">
          <h2>Cursos</h2>
          {cursos?.length ? (
            <ul className="cursos">
              {cursos.map((c) => (
                <li key={`${c.kind} ${c.slug}`}>
                  <h3>{c.title}</h3>
                  <p className="curso-dados">{[c.kind && `Formação com ${c.disciplines === 1 ? "1 disciplina" : `${c.disciplines} disciplinas`}`, c.teacher && `Com ${c.teacher}`, c.lessons === 1 ? "1 aula" : `${c.lessons} aulas`].filter(Boolean).join(", ")}</p>
                  {c.description && <p className="descricao">{c.description}</p>}
                  {/* O curso é do Proclamai360, outro projeto: precisa de carregamento completo. */}
                  <a className="botao" href={`/360/${c.kind ?? "curso"}/${c.slug}`} aria-label={`${c.open ? "Assistir" : "Quero estudar"}: ${c.title}`}>{c.open ? "Assistir" : "Quero estudar"}</a>
                </li>
              ))}
            </ul>
          ) : (
            <p className="vazio">{cursos ? "Nenhum curso aberto no momento." : "Os cursos não puderam ser carregados agora."} Acompanhe as novidades no <a href={REDES[0].url} target="_blank" rel="noopener noreferrer">Instagram da igreja</a>.</p>
          )}
          <p className="curso-aluno">Já é aluno? Abra as suas aulas pelo link que você recebeu no WhatsApp. Se perdeu, peça de novo à equipe do Ensinai.</p>
        </div>
      </section>
    </>
  );
}
