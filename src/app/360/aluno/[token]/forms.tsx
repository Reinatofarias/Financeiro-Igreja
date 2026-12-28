"use client";

import { useActionState } from "react";
import { joinCourse, markLesson } from "./actions";
import { FormMessage, SubmitButton } from "@/components/form";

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

export function JoinCourse({ token, slug, title }: { token: string; slug: string; title: string }) {
  const [state, action] = useActionState(joinCourse, null);
  return (
    <form action={action}>
      <input type="hidden" name="token" value={token} /><input type="hidden" name="slug" value={slug} />
      <SubmitButton variant="secondary">Entrar<span className="sr-only"> em {title}</span></SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}
