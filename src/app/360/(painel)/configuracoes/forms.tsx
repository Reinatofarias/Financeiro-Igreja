"use client";

import { useActionState } from "react";
import { FormMessage, SubmitButton } from "@/components/form";
import { Field, Input } from "@/components/ui";
import { saveGroup, setGroupActive } from "./actions";

export type GroupType = "setor" | "arca";
export type Group = { id: string; name: string; description?: string | null; color?: string; for_leaders?: boolean };

export function GroupForm({ type, group }: { type: GroupType; group?: Group }) {
  const [state, action] = useActionState(saveGroup, null);
  const id = `${type}-${group?.id ?? "novo"}`;
  return (
    // A chave limpa o formulário de criação depois de salvar e mostra o nome novo no de edição.
    <form key={`${group?.name}${group?.description}${group?.color}${group?.for_leaders}`} action={action} className="space-y-4">
      <input type="hidden" name="type" value={type} />
      {group && <input type="hidden" name="id" value={group.id} />}
      <div className={type === "arca" ? "grid grid-cols-[minmax(0,1fr)_5rem] gap-4" : "grid gap-4 sm:grid-cols-2"}>
        <Field label="Nome" htmlFor={`${id}-name`}><Input id={`${id}-name`} name="name" defaultValue={group?.name} required minLength={2} maxLength={80} autoComplete="off" /></Field>
        {type === "arca" ? (
          <Field label="Cor" htmlFor={`${id}-color`}><Input id={`${id}-color`} name="color" type="color" defaultValue={group?.color ?? "#6e0d1d"} className="p-1" /></Field>
        ) : (
          <Field label="O que o setor faz (opcional)" htmlFor={`${id}-description`}><Input id={`${id}-description`} name="description" defaultValue={group?.description ?? ""} maxLength={200} autoComplete="off" /></Field>
        )}
      </div>
      {type === "arca" && (
        <label className="flex min-h-10 items-center gap-2 text-sm"><input type="checkbox" name="for_leaders" defaultChecked={group?.for_leaders} className="h-5 w-5 accent-[var(--brand)]" /> É a arca onde os líderes são cuidados</label>
      )}
      <FormMessage state={state} />
      <SubmitButton>{group ? "Salvar" : type === "arca" ? "Criar arca" : "Criar setor"}</SubmitButton>
    </form>
  );
}

export function GroupActiveForm({ type, id, name, active }: { type: GroupType; id: string; name: string; active: boolean }) {
  const [state, action] = useActionState(setGroupActive, null);
  return (
    <form action={action} className="space-y-1">
      <input type="hidden" name="type" value={type} />
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="active" value={active ? "nao" : "sim"} />
      <SubmitButton variant={active ? "ghost" : "secondary"} confirm={active ? `Desativar ${name}? Sai das listas, e o histórico continua guardado. Você pode reativar depois.` : undefined}>{active ? "Desativar" : "Reativar"}</SubmitButton>
      {!state?.ok && <FormMessage state={state} />}
    </form>
  );
}
