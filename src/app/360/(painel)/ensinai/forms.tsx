"use client";

import { useVoice } from "@/components/church";
import { startTransition, useActionState, useEffect, useRef, useState, type ReactNode } from "react";
import { addStudent, deleteAssessment, deleteCourse, deleteLesson, moveLesson, publishCourse, removeStudent, renewLink, saveAssessment, saveCourse, saveGrades, saveLesson } from "./actions";
import type { Assessment, Course, Lesson, Student } from "./data";
import { FormMessage, SubmitButton } from "@/components/form";
import { Badge, buttonStyles, Field, Input, Textarea } from "@/components/ui";
import { formatGrade, portalMessage } from "@/lib/courses";
import { formatDateBR } from "@/lib/dates";
import type { ActionState } from "@/lib/errors";
import { whatsappUrl } from "@/lib/phone";

type Action = (state: ActionState, form: FormData) => Promise<ActionState>;
const box = "mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]";
const summary = "flex min-h-11 cursor-pointer items-center gap-3 py-2";

/** Formulário que não perde o que foi digitado quando dá erro. Com `reset`, esvazia depois de salvar. */
function Form({ action, label, pendingLabel = "Salvando…", reset, children }: { action: Action; label: string; pendingLabel?: string; reset?: boolean; children: ReactNode }) {
  const [state, run, pending] = useActionState(action, null);
  const ref = useRef<HTMLFormElement>(null);
  useEffect(() => { if (reset && state?.ok) ref.current?.reset(); }, [state, reset]);
  return (
    <form ref={ref} className="space-y-4" onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => run(data)); }}>
      {children}
      <FormMessage state={state} />
      <button className={buttonStyles.primary} disabled={pending}>{pending ? pendingLabel : label}</button>
    </form>
  );
}

/** Botão que envia só campos escondidos. */
function Quick({ action, values, children, variant = "secondary", confirm }: { action: Action; values: Record<string, string>; children: ReactNode; variant?: keyof typeof buttonStyles; confirm?: string }) {
  const [state, run] = useActionState(action, null);
  return (
    <form action={run}>
      {Object.entries(values).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}
      <SubmitButton variant={variant} confirm={confirm}>{children}</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

export function CourseForm({ course }: { course?: Course }) {
  return (
    <Form action={saveCourse} label={course ? "Salvar" : "Criar curso"}>
      {course && <input type="hidden" name="id" value={course.id} />}
      <Field label="Nome do curso" htmlFor="c-title"><Input id="c-title" name="title" required minLength={2} maxLength={100} defaultValue={course?.title} placeholder="Rota Proclamai" /></Field>
      <Field label="Quem ensina (opcional)" htmlFor="c-teacher"><Input id="c-teacher" name="teacher" maxLength={120} defaultValue={course?.teacher ?? ""} /></Field>
      <Field label="Descrição (opcional)" htmlFor="c-description" hint="Aparece no site e na página de inscrição."><Textarea id="c-description" name="description" rows={4} maxLength={3000} defaultValue={course?.description ?? ""} /></Field>
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="enrollment" defaultChecked={course?.enrollment ?? true} className={box} /><span>Aceitar novos alunos pelo site</span></label>
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="open" defaultChecked={course?.open_lessons ?? false} className={box} /><span>Deixar as aulas abertas no site, para qualquer pessoa assistir sem se inscrever</span></label>
    </Form>
  );
}

export function CourseStatus({ course, hasStudents }: { course: Course; hasStudents: boolean }) {
  return (
    <div className="flex flex-wrap gap-2">
      <Quick key={String(course.published)} action={publishCourse} values={{ id: course.id, published: course.published ? "nao" : "sim" }} variant={course.published ? "secondary" : "primary"}
        confirm={course.published && hasStudents ? "Tirar do site? Os alunos deixam de ver este curso até você publicar de novo." : undefined}>
        {course.published ? "Tirar do site" : "Publicar no site"}
      </Quick>
      {!hasStudents && <Quick action={deleteCourse} values={{ id: course.id }} variant="danger" confirm="Apagar este curso com todas as aulas?">Apagar</Quick>}
    </div>
  );
}

function LessonFields({ course, lesson }: { course: string; lesson?: Lesson }) {
  const id = (n: string) => `l-${lesson?.id ?? "nova"}-${n}`;
  return (
    <>
      <input type="hidden" name="course" value={course} />
      {lesson && <input type="hidden" name="id" value={lesson.id} />}
      <Field label="Nome da aula" htmlFor={id("title")}><Input id={id("title")} name="title" required minLength={2} maxLength={120} defaultValue={lesson?.title} /></Field>
      <Field label="Link do vídeo no YouTube" htmlFor={id("video")} hint="Envie o vídeo ao YouTube como “não listado” para ele só aparecer aqui."><Input id={id("video")} name="video" inputMode="url" maxLength={500} defaultValue={lesson?.video_id ? `https://youtu.be/${lesson.video_id}` : ""} placeholder="https://youtu.be/…" /></Field>
      <Field label="Texto da aula (opcional)" htmlFor={id("body")}><Textarea id={id("body")} name="body" rows={3} maxLength={5000} defaultValue={lesson?.body ?? ""} /></Field>
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Link do material (opcional)" htmlFor={id("material")} hint="Apostila no Google Drive, por exemplo."><Input id={id("material")} name="material" type="url" maxLength={1000} defaultValue={lesson?.material_url ?? ""} placeholder="https://" /></Field>
        <Field label="Abre no dia (opcional)" htmlFor={id("release")} hint="Em branco, já fica liberada."><Input id={id("release")} name="release" type="date" defaultValue={lesson?.release_on ?? ""} /></Field>
      </div>
    </>
  );
}

export function LessonEditor({ course, lessons, today }: { course: string; lessons: Lesson[]; today: string }) {
  const [adding, setAdding] = useState(!lessons.length); // continua aberto depois de salvar, para a próxima aula
  return (
    <div className="space-y-5">
      {lessons.length > 0 && (
        <ol className="divide-y divide-line">
          {lessons.map((l, i) => (
            <li key={l.id}>
              <details>
                <summary className={summary}>
                  <span className="num w-6 shrink-0 text-center text-muted">{i + 1}</span>
                  <span className="min-w-0 flex-1 font-medium">{l.title}</span>
                  {l.release_on && l.release_on > today ? <Badge tone="warn">Abre em {formatDateBR(l.release_on)}</Badge> : !l.video_id && <Badge>Sem vídeo</Badge>}
                </summary>
                <div className="space-y-4 pb-5 pt-2">
                  <Form action={saveLesson} label="Salvar aula"><LessonFields course={course} lesson={l} /></Form>
                  <div className="flex flex-wrap gap-2">
                    {i > 0 && <Quick action={moveLesson} values={{ id: l.id, to: "up" }}>Subir<span className="sr-only"> {l.title}</span></Quick>}
                    {i < lessons.length - 1 && <Quick action={moveLesson} values={{ id: l.id, to: "down" }}>Descer<span className="sr-only"> {l.title}</span></Quick>}
                    <Quick action={deleteLesson} values={{ id: l.id }} variant="danger" confirm={`Apagar a aula "${l.title}"?`}>Apagar aula</Quick>
                  </div>
                </div>
              </details>
            </li>
          ))}
        </ol>
      )}
      <details open={adding} onToggle={(e) => setAdding(e.currentTarget.open)} className="rounded-xl border border-line px-4">
        <summary className={`${summary} font-medium text-brand`}>Adicionar aula</summary>
        <div className="pb-4 pt-2"><Form action={saveLesson} label="Adicionar aula" reset><LessonFields course={course} /></Form></div>
      </details>
    </div>
  );
}

const plain = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

export function StudentList({ course, title, students, lessons, base }: { course: string; title: string; students: Student[]; lessons: number; base: string }) {
  const voice = useVoice();
  const [search, setSearch] = useState("");
  const words = plain(search).split(/\s+/).filter(Boolean);
  const shown = students.filter((s) => words.every((w) => plain(s.full_name).includes(w) || s.phone.includes(w)));
  return (
    <div className="space-y-4">
      {students.length > 8 && <Input type="search" aria-label="Procurar aluno" placeholder="Procurar por nome ou telefone" value={search} onChange={(e) => setSearch(e.target.value)} />}
      {students.length > 0 && (
        <ul className="divide-y divide-line">
          {shown.map((s) => (
            <li key={s.id} className="flex flex-wrap items-start gap-x-3 gap-y-2 py-3">
              <div className="min-w-0 flex-1 basis-44">
                <p className="font-medium">{s.full_name}</p>
                <p className="text-xs text-muted">{lessons > 0 && s.seen >= lessons ? "Assistiu a todas as aulas" : `Assistiu a ${s.seen} de ${lessons}`}</p>
              </div>
              <a href={whatsappUrl(s.phone, portalMessage(voice, s.full_name, title, `${base}/${s.token}`))} target="_blank" rel="noreferrer" className={buttonStyles.secondary} aria-label={`Mandar o link para ${s.full_name}`}>Mandar o link</a>
              <details className="basis-full sm:basis-auto">
                <summary className="flex min-h-10 cursor-pointer items-center text-sm text-muted">Mais<span className="sr-only"> sobre {s.full_name}</span></summary>
                <div className="flex flex-wrap gap-2 pt-1">
                  <Quick action={renewLink} values={{ student: s.id }} confirm={`Trocar o link de ${s.full_name}? O antigo para de funcionar.`}>Trocar o link</Quick>
                  <Quick action={removeStudent} values={{ course, student: s.id }} variant="danger" confirm={`Tirar ${s.full_name} do curso? As notas e o andamento dele neste curso são apagados.`}>Tirar do curso</Quick>
                </div>
              </details>
            </li>
          ))}
          {!shown.length && <li className="py-3 text-sm text-muted">Ninguém encontrado.</li>}
        </ul>
      )}
      <details className="rounded-xl border border-line px-4">
        <summary className={`${summary} font-medium text-brand`}>Adicionar aluno</summary>
        <div className="pb-4 pt-2">
          <Form action={addStudent} label="Adicionar aluno" reset>
            <input type="hidden" name="course" value={course} />
            <Field label="Nome" htmlFor="s-name"><Input id="s-name" name="name" required minLength={2} maxLength={120} /></Field>
            <Field label="WhatsApp, com DDD" htmlFor="s-phone"><Input id="s-phone" name="phone" type="tel" inputMode="tel" required maxLength={20} /></Field>
            <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="consent" required className={box} /><span>A pessoa autorizou a igreja a guardar estes dados.</span></label>
          </Form>
        </div>
      </details>
    </div>
  );
}

export function Grades({ course, assessments, students }: { course: string; assessments: Assessment[]; students: Student[] }) {
  return (
    <div className="space-y-4">
      {assessments.length > 0 && (
        <ul className="divide-y divide-line">
          {assessments.map((a) => {
            const given = students.filter((s) => a.grades[s.id] !== undefined).length;
            return (
              <li key={a.id}>
                <details>
                  <summary className={summary}><span className="min-w-0 flex-1 font-medium">{a.title}</span><span className="text-xs text-muted">{given} de {students.length} com nota</span></summary>
                  <div className="space-y-4 pb-5 pt-2">
                    {students.length ? (
                      <Form action={saveGrades} label="Salvar notas">
                        <input type="hidden" name="id" value={a.id} />
                        <p className="text-sm text-muted">De 0 a {formatGrade(a.max_grade)}. Deixe em branco quem ainda não fez.</p>
                        <ul className="space-y-2">
                          {students.map((s) => (
                            <li key={s.id} className="flex items-center gap-3">
                              <label htmlFor={`g-${a.id}-${s.id}`} className="min-w-0 flex-1 text-sm">{s.full_name}</label>
                              <div className="w-20"><Input id={`g-${a.id}-${s.id}`} name={`g:${s.id}`} inputMode="decimal" maxLength={6} defaultValue={a.grades[s.id] === undefined ? "" : formatGrade(a.grades[s.id])} /></div>
                            </li>
                          ))}
                        </ul>
                      </Form>
                    ) : <p className="text-sm text-muted">Quando houver alunos, as notas são lançadas aqui.</p>}
                    <Quick action={deleteAssessment} values={{ id: a.id }} variant="danger" confirm={`Apagar "${a.title}" e as notas dela?`}>Apagar avaliação</Quick>
                  </div>
                </details>
              </li>
            );
          })}
        </ul>
      )}
      <details className="rounded-xl border border-line px-4">
        <summary className={`${summary} font-medium text-brand`}>Nova avaliação</summary>
        <div className="pb-4 pt-2">
          <Form action={saveAssessment} label="Criar avaliação" reset>
            <input type="hidden" name="course" value={course} />
            <Field label="Nome" htmlFor="a-title"><Input id="a-title" name="title" required minLength={2} maxLength={100} placeholder="Prova final" /></Field>
            <Field label="Nota máxima" htmlFor="a-max"><Input id="a-max" name="max" inputMode="decimal" required maxLength={6} defaultValue="10" className="sm:max-w-40" /></Field>
          </Form>
        </div>
      </details>
    </div>
  );
}
