"use client";

import { useVoice } from "@/components/church";
import Link from "next/link";
import { startTransition, useActionState, useEffect, useRef, useState, type ReactNode } from "react";
import { PersonSearch } from "../forms";
import {
  addProgramStudent, addStudent, answerStudent, deleteAssessment, deleteCourse, deleteFile, deleteLesson, deleteProgram, dismissQuestion, finishUpload, linkStudent, moveDiscipline, moveLesson,
  publishCourse, publishProgram, removeProgramStudent, removeStudent, renewLink, saveAssessment, saveCourse, saveGrades, saveLesson, saveProgram, startUpload,
} from "./actions";
import type { Assessment, Course, CourseRow, Lesson, Program, Student, Thread } from "./data";
import { Chat } from "@/components/chat";
import { FormMessage, SubmitButton } from "@/components/form";
import { Badge, buttonStyles, Field, Input, Select, Textarea } from "@/components/ui";
import { answerMessage, checkFile, FILE_ACCEPT, formatGrade, lessonsLabel, portalMessage, STATUS, type Result, type Status } from "@/lib/courses";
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
  useEffect(() => {
    if (!state?.ok) return;
    if (reset) ref.current?.reset();
    // Sem isto, salvar de novo mandaria os mesmos arquivos outra vez.
    ref.current?.querySelectorAll<HTMLInputElement>("input[type=file]").forEach((i) => { i.value = ""; });
  }, [state, reset]);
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

export function CourseForm({ course, programs, program = "" }: { course?: Course; programs: Pick<Program, "id" | "title">[]; program?: string }) {
  const [part, setPart] = useState(course?.program_id ?? program);
  return (
    <Form action={saveCourse} label={course ? "Salvar" : part ? "Criar disciplina" : "Criar curso"}>
      {course && <input type="hidden" name="id" value={course.id} />}
      <Field label={part ? "Nome da disciplina" : "Nome do curso"} htmlFor="c-title"><Input id="c-title" name="title" required minLength={2} maxLength={100} defaultValue={course?.title} placeholder="Primeiros passos" /></Field>
      {programs.length > 0 && (
        <Field label="Faz parte de" htmlFor="c-program" hint={part ? "Quem está na formação entra nesta disciplina sozinho." : undefined}>
          <Select id="c-program" name="program" value={part} onChange={(e) => setPart(e.target.value)}>
            <option value="">Nenhuma formação, é um curso avulso</option>
            {programs.map((p) => <option key={p.id} value={p.id}>{p.title}</option>)}
          </Select>
        </Field>
      )}
      <Field label="Quem ensina (opcional)" htmlFor="c-teacher"><Input id="c-teacher" name="teacher" maxLength={120} defaultValue={course?.teacher ?? ""} /></Field>
      <Field label="Descrição (opcional)" htmlFor="c-description" hint="Aparece no site e na página de inscrição."><Textarea id="c-description" name="description" rows={4} maxLength={3000} defaultValue={course?.description ?? ""} /></Field>
      <Field label="Média para passar (opcional)" htmlFor="c-passing" hint="De 0 a 10. Em branco, ninguém fica em recuperação."><Input id="c-passing" name="passing" inputMode="decimal" maxLength={4} defaultValue={course?.passing_grade == null ? "" : formatGrade(course.passing_grade)} placeholder="7" className="sm:max-w-40" /></Field>
      {!part && <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="enrollment" defaultChecked={course?.enrollment ?? true} className={box} /><span>Aceitar novos alunos pelo site</span></label>}
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="open" defaultChecked={course?.open_lessons ?? false} className={box} /><span>Deixar as aulas abertas no site, para qualquer pessoa assistir sem se inscrever</span></label>
      {course && <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="finished" defaultChecked={course.finished} className={box} /><span>{part ? "Disciplina encerrada" : "Curso encerrado"}: as notas estão fechadas e cada aluno já vê se passou</span></label>}
    </Form>
  );
}

export function ProgramForm({ program }: { program?: Program }) {
  return (
    <Form action={saveProgram} label={program ? "Salvar" : "Criar formação"}>
      {program && <input type="hidden" name="id" value={program.id} />}
      <Field label="Nome da formação" htmlFor="f-title"><Input id="f-title" name="title" required minLength={2} maxLength={100} defaultValue={program?.title} placeholder="Formação de líderes" /></Field>
      <Field label="Descrição (opcional)" htmlFor="f-description" hint="Aparece no site e na página de inscrição."><Textarea id="f-description" name="description" rows={4} maxLength={3000} defaultValue={program?.description ?? ""} /></Field>
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="enrollment" defaultChecked={program?.enrollment ?? true} className={box} /><span>Aceitar novos alunos pelo site</span></label>
    </Form>
  );
}

export function ProgramStatus({ program, hasStudents, empty }: { program: Program; hasStudents: boolean; empty: boolean }) {
  return (
    <div className="flex flex-wrap gap-2">
      <Quick key={String(program.published)} action={publishProgram} values={{ id: program.id, published: program.published ? "nao" : "sim" }} variant={program.published ? "secondary" : "primary"}
        confirm={program.published ? "Tirar a formação do site? Ninguém mais consegue se inscrever até você publicar de novo. Quem já é aluno continua estudando." : undefined}>
        {program.published ? "Tirar do site" : "Publicar no site"}
      </Quick>
      {!hasStudents && empty && <Quick action={deleteProgram} values={{ id: program.id }} variant="danger" confirm="Apagar esta formação?">Apagar</Quick>}
    </div>
  );
}

export function Disciplines({ courses }: { courses: CourseRow[] }) {
  return (
    <ol className="divide-y divide-line">
      {courses.map((c, i) => (
        <li key={c.id} className="flex flex-wrap items-center gap-x-3 gap-y-2 py-3">
          <span className="num w-6 shrink-0 text-center text-muted">{i + 1}</span>
          <Link href={`/360/ensinai/${c.id}`} className="min-w-0 flex-1 basis-40 hover:underline">
            <span className="block font-medium">{c.title}</span>
            <span className="block text-xs text-muted">{[c.teacher, lessonsLabel(c.lessons)].filter(Boolean).join(", ")}</span>
          </Link>
          {c.finished ? <Badge tone="good">Encerrada</Badge> : !c.published && <Badge tone="warn">Fora do ar</Badge>}
          {courses.length > 1 && (
            <div className="flex gap-1">
              {i > 0 && <Quick action={moveDiscipline} values={{ id: c.id, to: "up" }} variant="ghost">Subir<span className="sr-only"> {c.title}</span></Quick>}
              {i < courses.length - 1 && <Quick action={moveDiscipline} values={{ id: c.id, to: "down" }} variant="ghost">Descer<span className="sr-only"> {c.title}</span></Quick>}
            </div>
          )}
        </li>
      ))}
    </ol>
  );
}

export function CourseStatus({ course, hasStudents }: { course: Course; hasStudents: boolean }) {
  return (
    <div className="flex flex-wrap gap-2">
      <Quick key={String(course.published)} action={publishCourse} values={{ id: course.id, published: course.published ? "nao" : "sim" }} variant={course.published ? "secondary" : "primary"}
        confirm={course.published && hasStudents ? "Tirar do ar? Os alunos deixam de ver estas aulas até você publicar de novo." : undefined}>
        {course.program_id ? (course.published ? "Tirar do ar" : "Liberar para os alunos") : course.published ? "Tirar do site" : "Publicar no site"}
      </Quick>
      {(course.program_id || !hasStudents) && <Quick action={deleteCourse} values={{ id: course.id }} variant="danger" confirm="Apagar com todas as aulas e arquivos?">Apagar</Quick>}
    </div>
  );
}

/** Manda o arquivo do navegador direto para o armazenamento, contando o andamento. */
function send(url: string, type: string, file: File, progress: (percent: number) => void) {
  return new Promise<boolean>((done) => {
    const request = new XMLHttpRequest();
    request.open("PUT", url);
    request.setRequestHeader("content-type", type);
    request.upload.onprogress = (e) => progress(Math.round((100 * e.loaded) / (e.total || 1)));
    request.onload = () => done(request.status >= 200 && request.status < 300);
    request.onerror = () => done(false);
    request.send(file);
  });
}

function LessonForm({ course, lesson }: { course: string; lesson?: Lesson }) {
  const [sending, setSending] = useState("");
  /** Salva a aula e depois manda os arquivos escolhidos. Se um falhar, a aula já está salva e a mensagem diz qual. */
  async function save(state: ActionState, form: FormData): Promise<ActionState> {
    const files = form.getAll("upload").filter((f): f is File => f instanceof File && f.size > 0);
    form.delete("upload");
    for (const f of files) {
      const check = checkFile(f.name, f.size);
      if ("problem" in check) return { ok: false, message: check.problem };
    }
    if (files.length || lesson?.files.length) form.set("files", "sim");
    const saved = await saveLesson(state, form);
    if (!saved?.ok || !saved.id || !files.length) return saved;
    const failed: string[] = [];
    try {
      for (const [i, f] of files.entries()) {
        const label = files.length > 1 ? `Enviando arquivo ${i + 1} de ${files.length}` : "Enviando o arquivo";
        setSending(`${label}…`);
        const target = await startUpload({ lesson: saved.id, name: f.name, size: f.size }).catch(() => null);
        const sent = target && "url" in target && (await send(target.url, target.type, f, (p) => setSending(`${label}: ${p}%`)));
        const kept = sent && (await finishUpload({ lesson: saved.id, path: target.path, name: f.name }).catch(() => null));
        if (!kept || !kept.ok) failed.push(f.name);
      }
    } finally {
      setSending("");
    }
    if (!failed.length) return saved;
    return { ok: !lesson, message: `A aula foi salva, mas não deu para enviar: ${failed.join(", ")}. Abra a aula na lista e envie de novo.` };
  }
  return <Form action={save} label={lesson ? "Salvar aula" : "Adicionar aula"} pendingLabel={sending || "Salvando…"} reset={!lesson}><LessonFields course={course} lesson={lesson} /></Form>;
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
      <Field label="PDF ou áudio (opcional)" htmlFor={id("upload")} hint="Apostila, slides ou o áudio da aula. Pode escolher vários, com até 50 MB cada."><Input id={id("upload")} name="upload" type="file" multiple accept={FILE_ACCEPT} className="py-2" /></Field>
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Link do material (opcional)" htmlFor={id("material")} hint="Uma página ou pasta na internet."><Input id={id("material")} name="material" type="url" maxLength={1000} defaultValue={lesson?.material_url ?? ""} placeholder="https://" /></Field>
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
                  {l.release_on && l.release_on > today ? <Badge tone="warn">Abre em {formatDateBR(l.release_on)}</Badge> : !l.video_id && !l.files.length && <Badge>Sem vídeo</Badge>}
                </summary>
                <div className="space-y-4 pb-5 pt-2">
                  <LessonForm course={course} lesson={l} />
                  {l.files.length > 0 && (
                    <ul className="divide-y divide-line rounded-xl border border-line px-3" aria-label="Arquivos da aula">
                      {l.files.map((f) => (
                        <li key={f.id} className="flex items-center gap-3 py-2 text-sm">
                          <a href={`/360/ensinai/arquivo/${f.id}`} target="_blank" rel="noreferrer" className="min-w-0 flex-1 break-words text-brand underline">{f.name}</a>
                          <span className="text-xs text-muted">{f.kind === "pdf" ? "PDF" : "Áudio"}</span>
                          <Quick action={deleteFile} values={{ id: f.id }} variant="ghost" confirm={`Apagar "${f.name}"?`}>Apagar<span className="sr-only"> {f.name}</span></Quick>
                        </li>
                      ))}
                    </ul>
                  )}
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
        <div className="pb-4 pt-2"><LessonForm course={course} /></div>
      </details>
    </div>
  );
}

const plain = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

const average = (r: Result) => (r.average === null ? "sem nota" : `média ${formatGrade(r.average)}`);
const StatusBadge = ({ status }: { status: Status }) => <Badge tone={STATUS[status].tone}>{STATUS[status].label}</Badge>;

/** Liga o aluno à ficha dele em Pessoas, quando o sistema não achou sozinho pelo WhatsApp e nome. */
function StudentPerson({ student, seesPeople }: { student: Student; seesPeople: boolean }) {
  const [state, action, pending] = useActionState(linkStudent, null);
  if (student.person_id) {
    return (
      <div className="flex flex-wrap items-center gap-2 text-sm">
        {seesPeople ? <Link href={`/360/pessoas/${student.person_id}`} className={buttonStyles.secondary}>Ver a ficha</Link> : <span className="text-muted">Ligado à ficha em Pessoas.</span>}
        <Quick action={linkStudent} values={{ student: student.id, person: "" }} variant="ghost" confirm={`A ficha não é de ${student.full_name}? O aluno continua no curso.`}>Desligar da ficha</Quick>
      </div>
    );
  }
  return (
    <details>
      <summary className="flex min-h-10 cursor-pointer items-center text-sm text-brand">Ligar à ficha em Pessoas</summary>
      <div className="space-y-3 pb-2">
        <PersonSearch id={`sp-${student.id}`}>
          {(p) => <form action={action}><input type="hidden" name="student" value={student.id} /><input type="hidden" name="person" value={p.id} /><button className={buttonStyles.secondary} disabled={pending}>Ligar</button></form>}
        </PersonSearch>
        <FormMessage state={state} />
      </div>
    </details>
  );
}

type Row = Student & { seen?: number; result?: Result; final?: Status; courses?: Record<string, Result> };
type StudentListProps = {
  /** `managed`: disciplina de uma formação, onde o aluno entra e sai pela formação. */
  group: { course: string; managed?: boolean } | { program: string };
  title: string; students: Row[]; lessons?: number; disciplines?: { id: string; title: string }[]; base: string; seesPeople: boolean;
};

export function StudentList({ group, title, students, lessons = 0, disciplines = [], base, seesPeople }: StudentListProps) {
  const voice = useVoice();
  const [search, setSearch] = useState("");
  const words = plain(search).split(/\s+/).filter(Boolean);
  const shown = students.filter((s) => words.every((w) => plain(s.full_name).includes(w) || s.phone.includes(w)));
  const program = "program" in group;
  const values: Record<string, string> = program ? { program: group.program } : { course: group.course };
  const managed = !program && group.managed;
  return (
    <div className="space-y-4">
      {students.length > 8 && <Input type="search" aria-label="Procurar aluno" placeholder="Procurar por nome ou telefone" value={search} onChange={(e) => setSearch(e.target.value)} />}
      {students.length > 0 && (
        <ul className="divide-y divide-line">
          {shown.map((s) => (
            <li key={s.id} className="flex flex-wrap items-start gap-x-3 gap-y-2 py-3">
              <div className="min-w-0 flex-1 basis-44">
                <p className="flex flex-wrap items-center gap-2 font-medium">{s.full_name}{s.final ? <StatusBadge status={s.final} /> : s.result && s.result.status !== "cursando" && <StatusBadge status={s.result.status} />}</p>
                {s.seen !== undefined && <p className="text-xs text-muted">{lessons > 0 && s.seen >= lessons ? "Assistiu a todas as aulas" : `Assistiu a ${s.seen} de ${lessons}`}{s.result && s.result.average !== null && `, ${average(s.result)}`}</p>}
              </div>
              <a href={whatsappUrl(s.phone, portalMessage(voice, s.full_name, title, `${base}/${s.token}`))} target="_blank" rel="noreferrer" className={buttonStyles.secondary} aria-label={`Mandar o link para ${s.full_name}`}>Mandar o link</a>
              {disciplines.length > 0 && (
                <details className="basis-full">
                  <summary className="flex min-h-10 cursor-pointer items-center text-sm text-brand">Boletim<span className="sr-only"> de {s.full_name}</span></summary>
                  <ul className="divide-y divide-line rounded-xl border border-line px-3 text-sm">
                    {disciplines.map((d) => {
                      const r = s.courses?.[d.id];
                      return <li key={d.id} className="flex flex-wrap items-center gap-2 py-2"><span className="min-w-0 flex-1 basis-32">{d.title}</span>{r && <><span className="num text-muted">{average(r)}</span><StatusBadge status={r.status} /></>}</li>;
                    })}
                  </ul>
                </details>
              )}
              <details className="basis-full">
                <summary className="flex min-h-10 cursor-pointer items-center text-sm text-muted">Mais<span className="sr-only"> sobre {s.full_name}</span></summary>
                <div className="space-y-3 pt-1">
                  <StudentPerson student={s} seesPeople={seesPeople} />
                  <div className="flex flex-wrap gap-2">
                    <Quick action={renewLink} values={{ student: s.id }} confirm={`Trocar o link de ${s.full_name}? O antigo para de funcionar.`}>Trocar o link</Quick>
                    {!managed && <Quick action={program ? removeProgramStudent : removeStudent} values={{ ...values, student: s.id }} variant="danger"
                      confirm={program ? `Tirar ${s.full_name} da formação? As notas, as conversas e o andamento em todas as disciplinas são apagados.` : `Tirar ${s.full_name} do curso? As notas, as conversas e o andamento neste curso são apagados.`}>{program ? "Tirar da formação" : "Tirar do curso"}</Quick>}
                  </div>
                </div>
              </details>
            </li>
          ))}
          {!shown.length && <li className="py-3 text-sm text-muted">Ninguém encontrado.</li>}
        </ul>
      )}
      {managed ? <p className="text-sm text-muted">Os alunos entram e saem pela formação, e aparecem aqui sozinhos.</p> : (
        <details className="rounded-xl border border-line px-4">
          <summary className={`${summary} font-medium text-brand`}>Adicionar aluno</summary>
          <div className="pb-4 pt-2">
            <Form action={program ? addProgramStudent : addStudent} label="Adicionar aluno" reset>
              {Object.entries(values).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}
              <Field label="Nome" htmlFor="s-name"><Input id="s-name" name="name" required minLength={2} maxLength={120} /></Field>
              <Field label="WhatsApp, com DDD" htmlFor="s-phone"><Input id="s-phone" name="phone" type="tel" inputMode="tel" required maxLength={20} /></Field>
              <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="consent" required className={box} /><span>A pessoa autorizou a igreja a guardar estes dados.</span></label>
            </Form>
          </div>
        </details>
      )}
    </div>
  );
}

/** Começa aberto ou fechado, mas não muda sozinho: responder não pode esconder a conversa. */
function OpenDetails({ open, children }: { open: boolean; children: ReactNode }) {
  const [shown, setShown] = useState(open);
  return <details open={shown} onToggle={(e) => setShown(e.currentTarget.open)}>{children}</details>;
}

/** As conversas com cada aluno, uma por aula. Só o aluno e a equipe do Ensinai leem. */
export function Questions({ threads, base, timezone }: { threads: Thread[]; base: string; timezone: string }) {
  const voice = useVoice();
  return (
    <ul className="divide-y divide-line">
      {threads.map((t) => (
        <li key={`${t.lesson.id} ${t.student.id}`}>
          <OpenDetails open={t.waiting}>
            <summary className={summary}>
              <span className="min-w-0 flex-1"><span className="block font-medium">{t.student.full_name}</span><span className="block text-xs text-muted">{t.lesson.title}</span></span>
              {t.waiting && <Badge tone="warn">Responder</Badge>}
            </summary>
            <div className="space-y-4 pb-5 pt-2">
              <Chat timezone={timezone} messages={t.messages} side="team" other={t.student.full_name.split(" ")[0]} />
              <Form action={answerStudent} label="Responder" pendingLabel="Enviando…" reset>
                <input type="hidden" name="lesson" value={t.lesson.id} /><input type="hidden" name="student" value={t.student.id} />
                <Field label="Sua resposta" htmlFor={`q-${t.lesson.id}-${t.student.id}`} hint="Só este aluno lê."><Textarea id={`q-${t.lesson.id}-${t.student.id}`} name="body" rows={3} required maxLength={3000} /></Field>
              </Form>
              {t.waiting && <Quick action={dismissQuestion} values={{ lesson: t.lesson.id, student: t.student.id }} variant="ghost">Não precisa responder</Quick>}
              {t.unread && <a href={whatsappUrl(t.student.phone, answerMessage(voice, t.student.full_name, t.lesson.title, `${base}/${t.student.token}/${t.lesson.id}`))} target="_blank" rel="noreferrer" className={buttonStyles.secondary}>Avisar no WhatsApp que respondi</a>}
            </div>
          </OpenDetails>
        </li>
      ))}
    </ul>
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
                        <p className="text-sm text-muted">De 0 a {formatGrade(a.max_grade)}. Deixe em branco quem ainda não fez. O comentário aparece só para o aluno.</p>
                        <ul className="space-y-2">
                          {students.map((s) => (
                            <li key={s.id} className="flex flex-wrap items-center gap-x-3 gap-y-1">
                              <label htmlFor={`g-${a.id}-${s.id}`} className="min-w-0 flex-1 text-sm">{s.full_name}</label>
                              <div className="w-20"><Input id={`g-${a.id}-${s.id}`} name={`g:${s.id}`} inputMode="decimal" maxLength={6} defaultValue={a.grades[s.id] === undefined ? "" : formatGrade(a.grades[s.id].grade)} /></div>
                              <details open={!!a.grades[s.id]?.comment} className="basis-full">
                                <summary className="cursor-pointer text-xs text-muted">Comentário<span className="sr-only"> para {s.full_name}</span></summary>
                                <Textarea name={`c:${s.id}`} aria-label={`Comentário para ${s.full_name}`} rows={2} maxLength={500} defaultValue={a.grades[s.id]?.comment ?? ""} className="mt-1" />
                              </details>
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
