/** O que o site mostra de um curso, sem login. Vem pronto do banco (app.public_course). */
export type PublicCourse = { slug: string; title: string; description: string | null; teacher: string | null; enrollment: boolean; open: boolean; lessons: number };
/** Sem `body`, `video`, `material` e `seen` quando a aula está fechada para quem pediu. */
export type PublicLesson = { id: string; title: string; release_on: string | null; body?: string | null; video?: string | null; material?: string | null; seen?: boolean };
export type CourseWithLessons = PublicCourse & { list: PublicLesson[] };
export type Portal = { name: string; courses: (CourseWithLessons & { grades: { title: string; max: number; grade: number | null }[] })[]; others: PublicCourse[] };

/** O código do vídeo em qualquer endereço do YouTube, ou nulo. */
export function youtubeId(input: string): string | null {
  const text = input.trim();
  let url: URL;
  try {
    url = new URL(/^https?:\/\//i.test(text) ? text : `https://${text}`);
  } catch {
    return null;
  }
  const host = url.hostname.toLowerCase().replace(/^(www|m|music)\./, "");
  const id = host === "youtu.be" ? url.pathname.split("/")[1]
    : host === "youtube.com" || host === "youtube-nocookie.com" ? (url.searchParams.get("v") ?? url.pathname.match(/^\/(?:embed|shorts|live)\/([^/]+)/)?.[1]) : null;
  return id && /^[A-Za-z0-9_-]{11}$/.test(id) ? id : null;
}

/** Aberta: tem conteúdo e já foi liberada. */
export const isOpen = (l: PublicLesson) => l.seen !== undefined;

/** "8,5" vira 8.5; em branco vira nulo; o que não é nota vira undefined. */
export function parseGrade(text: string): number | null | undefined {
  const t = text.trim().replace(",", ".");
  if (!t) return null;
  return /^\d{1,3}(\.\d{1,2})?$/.test(t) ? Number(t) : undefined;
}
export const formatGrade = (n: number) => n.toLocaleString("pt-BR", { maximumFractionDigits: 2 });
export const lessonsLabel = (n: number) => (n === 1 ? "1 aula" : `${n} aulas`);

const first = (name: string) => name.trim().split(/\s+/)[0];

/** Vai para o aluno com o link pessoal do portal. */
export function portalMessage(name: string, course: string, url: string): string {
  return `Olá, ${first(name)}! Aqui é do Ensinai, da Comunidade Proclamai. Este é o seu link para assistir às aulas de "${course}" e ver as suas notas: ${url}\n\nEle é só seu. Guarde esta mensagem.`;
}
export function courseShareText(c: Pick<PublicCourse, "title" | "enrollment">, url: string): string {
  return `*${c.title}*\nEnsinai, Comunidade Proclamai\n\n${c.enrollment ? "Inscreva-se" : "Assista"}: ${url}`;
}
