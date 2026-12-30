"use client";

import { useVoice } from "@/components/church";
import { startTransition, useActionState } from "react";
import { enroll } from "./actions";
import { FormMessage } from "@/components/form";
import { buttonStyles, Field, Input } from "@/components/ui";

export function EnrollForm({ slug, program }: { slug: string; program?: boolean }) {
  const voice = useVoice();
  const [state, action, pending] = useActionState(enroll, null);
  if (state?.ok) return <p role="status" className="rounded-xl bg-bg p-4 text-sm font-medium">{state.message}</p>;
  return (
    // Sem o preventDefault, o React limparia os campos quando faltasse algo.
    <form onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-4">
      <h2 className="text-lg font-semibold">Faça a sua inscrição</h2>
      <input type="hidden" name="slug" value={slug} />
      {program && <input type="hidden" name="program" value="sim" />}
      <Field label="Seu nome" htmlFor="i-name"><Input id="i-name" name="name" required minLength={2} maxLength={120} autoComplete="name" /></Field>
      <Field label="WhatsApp, com DDD" htmlFor="i-phone"><Input id="i-phone" name="phone" type="tel" inputMode="tel" required maxLength={20} autoComplete="tel-national" placeholder="(81) 90000-0000" /></Field>
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="consent" required className="mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]" /><span>Autorizo a {voice.name} a guardar estes dados, o meu andamento e as minhas notas para organizar os estudos e falar comigo pelo WhatsApp. Posso pedir para apagar quando quiser.</span></label>
      <div className="hidden" aria-hidden><label>Não preencha<input name="site" tabIndex={-1} autoComplete="off" /></label></div>
      <button className={`${buttonStyles.primary} min-h-12 w-full text-base`} disabled={pending}>{pending ? "Enviando…" : "Quero estudar"}</button>
      <FormMessage state={state} />
    </form>
  );
}
