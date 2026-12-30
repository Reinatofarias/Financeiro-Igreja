"use client";

import { startTransition, useActionState, useEffect, useRef } from "react";
import { askTeacher, joinCourse, markLesson, readAnswers } from "./actions";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Field, Textarea } from "@/components/ui";

export function MarkLesson({ token, lesson, seen }: { token: string; lesson: string; seen: boolean }) {
  const [state, action] = useActionState(markLesson, null);
  return (
    <form action={action}>
      <input type="hidden" name="token" value={token} /><input type="hidden" name="lesson" value={lesson} /><input type="hidden" name="seen" value={seen ? "nao" : "sim"} />
      <SubmitButton variant={seen ? "secondary" : "primary"}>{seen ? "Desmarcar aula" : "Já assisti"}</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

export function JoinCourse({ token, slug, title, program }: { token: string; slug: string; title: string; program?: boolean }) {
  const [state, action] = useActionState(joinCourse, null);
  return (
    <form action={action}>
      <input type="hidden" name="token" value={token} /><input type="hidden" name="slug" value={slug} />
      {program && <input type="hidden" name="program" value="sim" />}
      <SubmitButton variant="secondary">Entrar<span className="sr-only"> em {title}</span></SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

export function AskTeacher({ token, lesson, unread, first }: { token: string; lesson: string; unread: boolean; first: boolean }) {
  const [state, action, pending] = useActionState(askTeacher, null);
  const ref = useRef<HTMLFormElement>(null);
  useEffect(() => { if (state?.ok) ref.current?.reset(); }, [state]);
  useEffect(() => { if (unread) startTransition(() => readAnswers(token, lesson)); }, [unread, token, lesson]);
  return (
    <form ref={ref} onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-3">
      <input type="hidden" name="token" value={token} /><input type="hidden" name="lesson" value={lesson} />
      <Field label={first ? "Dúvida ou atividade" : "Escrever de novo"} htmlFor="p-body" hint="Só a equipe do Ensinai lê."><Textarea id="p-body" name="body" rows={3} required maxLength={3000} /></Field>
      <FormMessage state={state} />
      <button className={buttonStyles.secondary} disabled={pending}>{pending ? "Enviando…" : "Enviar ao professor"}</button>
    </form>
  );
}
