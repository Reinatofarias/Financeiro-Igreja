"use client";

import { startTransition, useActionState } from "react";
import { registerForEvent } from "./actions";
import { FormMessage } from "@/components/form";
import { buttonStyles, Field, Input, Select } from "@/components/ui";
import { peopleLabel } from "@/lib/events";

export function RegistrationForm({ slug, left }: { slug: string; left: number | null }) {
  const [state, action, pending] = useActionState(registerForEvent, null);
  const max = Math.min(10, left ?? 10);
  const check = "flex min-h-10 items-start gap-3 text-sm";
  const box = "mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]";
  return (
    // Sem o preventDefault, o React limparia os campos quando faltasse algo.
    <form onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-4">
      <h2 className="text-lg font-semibold">Faça a sua inscrição</h2>
      <input type="hidden" name="slug" value={slug} />
      <Field label="Seu nome" htmlFor="i-name"><Input id="i-name" name="name" required minLength={2} maxLength={120} autoComplete="name" /></Field>
      <Field label="WhatsApp, com DDD" htmlFor="i-phone"><Input id="i-phone" name="phone" type="tel" inputMode="tel" required maxLength={20} autoComplete="tel-national" placeholder="(81) 90000-0000" /></Field>
      {max > 1 && (
        <Field label="Quantas pessoas vêm, contando você?" htmlFor="i-people">
          <Select id="i-people" name="people" defaultValue="1">{Array.from({ length: max }, (_, i) => <option key={i} value={i + 1}>{i ? peopleLabel(i + 1) : "Só eu"}</option>)}</Select>
        </Field>
      )}
      <label className={check}><input type="checkbox" name="first" className={box} /><span>É a minha primeira vez na Proclamai.</span></label>
      <label className={check}><input type="checkbox" name="consent" required className={box} /><span>Autorizo a Comunidade Proclamai a guardar estes dados para organizar o evento e falar comigo pelo WhatsApp. Posso pedir para apagar quando quiser.</span></label>
      <div className="hidden" aria-hidden><label>Não preencha<input name="site" tabIndex={-1} autoComplete="off" /></label></div>
      <button className={`${buttonStyles.primary} min-h-12 w-full text-base`} disabled={pending}>{pending ? "Enviando…" : "Quero participar"}</button>
      <FormMessage state={state} />
    </form>
  );
}
