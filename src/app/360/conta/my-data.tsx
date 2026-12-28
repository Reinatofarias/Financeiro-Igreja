"use client";

import { useActionState, useTransition } from "react";
import { FormMessage } from "@/components/form";
import { buttonStyles, Field, Input } from "@/components/ui";
import { formatPhone } from "@/lib/phone";
import { saveMyData } from "./actions";

export type MyPerson = { full_name: string | null; phone: string | null; birth_date: string | null; kind: string | null };

export function MyData({ person, email }: { person: MyPerson; email: string }) {
  const [state, action, pending] = useActionState(saveMyData, null);
  const [, start] = useTransition();
  return (
    <form
      className="space-y-4"
      action={action}
      // Sem o envio padrão, que limparia os campos quando falta corrigir algo.
      onSubmit={(e) => {
        e.preventDefault();
        const data = new FormData(e.currentTarget);
        start(() => action(data));
      }}
    >
      <Field label="Nome completo" htmlFor="c-name"><Input id="c-name" name="name" defaultValue={person.full_name ?? ""} required minLength={2} maxLength={120} autoComplete="name" /></Field>
      <Field label="WhatsApp" htmlFor="c-phone" hint="Com DDD."><Input id="c-phone" name="phone" type="tel" inputMode="tel" defaultValue={formatPhone(person.phone)} maxLength={20} autoComplete="tel-national" /></Field>
      <Field label="Data de nascimento" htmlFor="c-birth"><Input id="c-birth" name="birth" type="date" defaultValue={person.birth_date ?? ""} autoComplete="bday" /></Field>
      <Field label="E-mail de entrada" htmlFor="c-email" hint="Para trocar, fale com quem administra o sistema."><Input id="c-email" type="email" value={email} readOnly className="text-muted" /></Field>
      <FormMessage state={state} />
      <button type="submit" className={buttonStyles.primary} disabled={pending}>{pending ? "Salvando…" : "Salvar meus dados"}</button>
    </form>
  );
}
