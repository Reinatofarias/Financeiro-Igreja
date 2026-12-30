import { firstName, say, type Voice } from "./messages.ts";

/** O que o site mostra de um curso, sem login. Vem pronto do banco (app.public_course). */
export type PublicCourse = { slug: string; title: string; description: string | null; teacher: string | null; enrollment: boolean; open: boolean; lessons: number; program?: { slug: string; title: string } | null };
/** Formação: várias disciplinas com uma inscrição só. */
export type PublicProgram = PublicCourse & { kind: "formacao"; disciplines: number };
export type ProgramWithCourses = PublicProgram & { list: PublicCourse[] };
export type LessonFile = { id: string; kind: "pdf" | "audio"; name: string };
export type ChatMessage = { team: boolean; body: string; at: string };
/** Sem `body`, `video`, `material` e `seen` quando a aula está fechada para quem pediu. */
export type PublicLesson = { id: string; title: string; release_on: string | null; body?: string | null; video?: string | null; material?: string | null; seen?: boolean; files?: LessonFile[]; chat?: ChatMessage[]; answered?: boolean };
export type CourseWithLessons = PublicCourse & { list: PublicLesson[] };
export type Status = "cursando" | "falta_nota" | "aprovado" | "recuperacao" | "concluido";
export type Result = { average: number | null; status: Status };
export type PortalCourse = CourseWithLessons & { in: string | null; result: Result & { passing: number | null }; grades: { title: string; max: number; grade: number | null; comment: string | null }[] };
export type Portal = { name: string; programs: { slug: string; title: string; status: Status }[]; courses: PortalCourse[]; others: (PublicCourse | PublicProgram)[] };

/** A situação vem pronta do banco (app.course_result). Aqui só o nome e a cor. */
export const STATUS: Record<Status, { label: string; tone: "neutral" | "good" | "warn" | "info" }> = {
  cursando: { label: "Cursando", tone: "neutral" },
  falta_nota: { label: "Falta nota", tone: "warn" },
  aprovado: { label: "Aprovado", tone: "good" },
  recuperacao: { label: "Em recuperação", tone: "warn" },
  concluido: { label: "Concluído", tone: "good" },
};
export const isProgram = (c: PublicCourse | PublicProgram): c is PublicProgram => "kind" in c;

const FILE_TYPES: Record<string, string> = { pdf: "application/pdf", mp3: "audio/mpeg", m4a: "audio/mp4", aac: "audio/aac", ogg: "audio/ogg" };
export const FILE_ACCEPT = Object.keys(FILE_TYPES).map((e) => `.${e}`).join(",");
export const FILE_LIMIT = 50 * 1024 * 1024;
/** A extensão e o tipo do arquivo da aula, ou o motivo de não servir. */
export function checkFile(name: string, size: number): { ext: string; type: string } | { problem: string } {
  const ext = name.toLowerCase().match(/\.([a-z0-9]+)$/)?.[1] ?? "";
  if (!FILE_TYPES[ext]) return { problem: `"${name}" não serve. Envie PDF ou áudio em MP3, M4A, AAC ou OGG.` };
  if (size <= 0 || size > FILE_LIMIT) return { problem: `"${name}" precisa ter até 50 MB.` };
  return { ext, type: FILE_TYPES[ext] };
}
/** O nome que o aluno lê: sem a extensão. */
export const fileTitle = (name: string) => name.replace(/\.[A-Za-z0-9]{2,4}$/, "").replaceAll("_", " ").trim().slice(0, 160) || "Arquivo";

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

/** Vai para o aluno com o link pessoal do portal. */
export function portalMessage(voice: Voice, name: string, course: string, url: string): string {
  return say(voice, "ensinai_link", { nome: firstName(name), curso: course, link: url });
}
/** Avisa o aluno de que o professor respondeu. O link abre direto na aula. */
export function answerMessage(voice: Voice, name: string, lesson: string, url: string): string {
  return say(voice, "ensinai_resposta", { nome: firstName(name), aula: lesson, link: url });
}
export function courseShareText(church: string, c: Pick<PublicCourse, "title" | "enrollment">, url: string): string {
  return `*${c.title}*\nEnsinai, ${church}\n\n${c.enrollment ? "Inscreva-se" : "Assista"}: ${url}`;
}
export const disciplinesLabel = (n: number) => (n === 1 ? "1 disciplina" : `${n} disciplinas`);
