import "server-only";
import { SISTEMA } from "./sistema";

export type Curso = { slug: string; title: string; description: string | null; teacher: string | null; enrollment: boolean; open: boolean; lessons: number; kind?: "formacao"; disciplines?: number };

/** Cursos publicados no Proclamai360, atualizados a cada 5 minutos. Nulo quando ele não responde. */
export async function buscarCursos(): Promise<Curso[] | null> {
  try {
    const r = await fetch(`${SISTEMA}/360/api/cursos`, { next: { revalidate: 300 }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) throw new Error(String(r.status));
    return (await r.json()) as Curso[];
  } catch (e) {
    console.error("cursos: o Proclamai360 não respondeu", (e as Error).message);
    return null;
  }
}
