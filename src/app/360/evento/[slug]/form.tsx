"use client";

import { useVoice } from "@/components/church";
import { startTransition, useActionState, useRef, useState } from "react";
import { registerForEvent } from "./actions";
import { FormMessage } from "@/components/form";
import { buttonStyles, Field, Input, Select } from "@/components/ui";
import { peopleLabel } from "@/lib/events";

const check = "flex min-h-11 items-start gap-3 text-sm";
const box = "mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]";

type Copy = { phone: string; city: string };

function Person({ id, number, alone, copy, onRemove }: { id: number; number: number; alone: boolean; copy?: Copy; onRemove?: () => void }) {
  const [type, setType] = useState("cpf");
  const first = number === 1;
  return (
    <fieldset className={alone ? "space-y-4" : "space-y-4 rounded-xl border border-line p-4"}>
      <legend className={alone ? "sr-only" : "px-1 text-sm font-semibold"}>{first ? "Você" : `Pessoa ${number}`}</legend>
      <input type="hidden" name="person" value={id} />
      <Field label="Nome e sobrenome" htmlFor={`n-${id}`}><Input id={`n-${id}`} name={`name.${id}`} required minLength={5} maxLength={120} autoComplete={first ? "name" : "off"} /></Field>
      <Field label="Telefone, com DDD" htmlFor={`t-${id}`} hint={copy ? "Copiamos o seu. Troque se a pessoa tiver outro." : undefined}><Input id={`t-${id}`} name={`phone.${id}`} type="tel" inputMode="tel" required maxLength={20} autoComplete={first ? "tel-national" : "off"} placeholder="(81) 90000-0000" defaultValue={copy?.phone} /></Field>
      <Field label="Cidade" htmlFor={`c-${id}`}><Input id={`c-${id}`} name={`city.${id}`} required minLength={2} maxLength={80} autoComplete={first ? "address-level2" : "off"} defaultValue={copy?.city} /></Field>
      <div className="grid grid-cols-[6.5rem_minmax(0,1fr)] gap-3">
        <Field label="Documento" htmlFor={`d-${id}`}><Select id={`d-${id}`} name={`type.${id}`} value={type} onChange={(e) => setType(e.target.value)}><option value="cpf">CPF</option><option value="rg">RG</option></Select></Field>
        <Field label={type === "cpf" ? "Número do CPF" : "Número do RG"} htmlFor={`o-${id}`}><Input id={`o-${id}`} name={`document.${id}`} required inputMode={type === "cpf" ? "numeric" : "text"} minLength={type === "cpf" ? 11 : 4} maxLength={20} autoComplete="off" placeholder={type === "cpf" ? "000.000.000-00" : undefined} /></Field>
      </div>
      <label className={check}><input type="checkbox" name={`first.${id}`} className={box} /><span>É a primeira vez na igreja.</span></label>
      {onRemove && <button type="button" onClick={onRemove} className={buttonStyles.ghost}>Tirar esta pessoa</button>}
    </fieldset>
  );
}

/** Uma inscrição para cada pessoa. Quem traz a família preenche todos de uma vez. */
export function RegistrationForm({ slug, left }: { slug: string; left: number | null }) {
  const voice = useVoice();
  const [state, action, pending] = useActionState(registerForEvent, null);
  const [people, setPeople] = useState<{ id: number; copy?: Copy }[]>([{ id: 1 }]);
  const form = useRef<HTMLFormElement>(null);
  const max = Math.min(10, left ?? 10);
  const add = () => {
    const data = new FormData(form.current!);
    const id = people[people.length - 1].id + 1;
    setPeople([...people, { id, copy: { phone: String(data.get("phone.1") ?? ""), city: String(data.get("city.1") ?? "") } }]);
    requestAnimationFrame(() => document.getElementById(`n-${id}`)?.focus());
  };
  return (
    // Sem o preventDefault, o React limparia os campos quando faltasse algo.
    <form ref={form} onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-5">
      <div>
        <h2 className="text-lg font-semibold">Faça a sua inscrição</h2>
        <p className="mt-1 text-sm text-muted">Cada pessoa recebe o próprio ingresso.</p>
      </div>
      <input type="hidden" name="slug" value={slug} />
      {people.map((p, i) => <Person key={p.id} id={p.id} number={i + 1} alone={people.length === 1} copy={p.copy} onRemove={i ? () => setPeople(people.filter((x) => x.id !== p.id)) : undefined} />)}
      {people.length < max && <button type="button" onClick={add} className={`${buttonStyles.secondary} min-h-11 w-full`}>Inscrever mais uma pessoa</button>}
      <Field label="E-mail" htmlFor="i-email" hint={people.length > 1 ? "Um só para todos. É para onde vão os ingressos." : "É para onde vai o ingresso."}><Input id="i-email" name="email" type="email" inputMode="email" required maxLength={254} autoComplete="email" /></Field>
      <label className={check}><input type="checkbox" name="consent" required className={box} /><span>Autorizo a {voice.name} a guardar estes dados para organizar o evento e falar comigo{people.length > 1 && ", e confirmo que as outras pessoas também autorizam"}. O CPF ou RG sai do sistema 30 dias depois do evento, e posso pedir para apagar tudo quando quiser.</span></label>
      <div className="hidden" aria-hidden><label>Não preencha<input name="site" tabIndex={-1} autoComplete="off" /></label></div>
      <button className={`${buttonStyles.primary} min-h-12 w-full text-base`} disabled={pending}>{pending ? "Enviando…" : people.length > 1 ? `Inscrever ${peopleLabel(people.length)}` : "Quero participar"}</button>
      <FormMessage state={state} />
    </form>
  );
}
