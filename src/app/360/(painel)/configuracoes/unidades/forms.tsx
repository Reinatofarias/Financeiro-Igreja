"use client";

import { useActionState } from "react";
import { moveUnit, saveUnit, setUnitActive } from "./actions";
import { FormMessage, SubmitButton } from "@/components/form";
import { Field, Input, Select } from "@/components/ui";
import type { Unit } from "@/components/unit-picker";

export function UnitForm({ unit }: { unit?: Unit }) {
  const [state, action] = useActionState(saveUnit, null);
  const id = `unidade-${unit?.id ?? "nova"}`;
  return (
    <form key={unit?.name} action={action} className="space-y-4">
      {unit && <input type="hidden" name="id" value={unit.id} />}
      <Field label="Nome da unidade" htmlFor={id}><Input id={id} name="name" defaultValue={unit?.name} required minLength={2} maxLength={120} autoComplete="off" placeholder={unit ? undefined : "Congregação do bairro"} /></Field>
      {!unit && <label className="flex min-h-10 items-start gap-2 text-sm"><input type="checkbox" name="copy" defaultChecked className="mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]" /><span>Começar com os mesmos setores e funções de escala da sede, sem pessoas nem líderes</span></label>}
      <FormMessage state={state} />
      <SubmitButton>{unit ? "Salvar" : "Criar unidade"}</SubmitButton>
    </form>
  );
}

export function UnitActiveForm({ id, name, active }: { id: string; name: string; active: boolean }) {
  const [state, action] = useActionState(setUnitActive, null);
  return (
    <form action={action} className="space-y-1">
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="active" value={active ? "nao" : "sim"} />
      <SubmitButton variant={active ? "ghost" : "secondary"} confirm={active ? `Desativar ${name}? Ela sai das escolhas, e o histórico continua guardado. Você pode reativar depois.` : undefined}>{active ? "Desativar" : "Reativar"}</SubmitButton>
      {!state?.ok && <FormMessage state={state} />}
    </form>
  );
}

const HINT = { pessoa: "Os setores e as arcas de que a pessoa participa não mudam.", arca: "Quem lidera e o histórico vão junto. As pessoas da arca continuam na unidade delas.", setor: "Quem lidera, as escalas e o histórico vão junto. As pessoas do setor continuam na unidade delas." };

/** Leva uma pessoa, uma arca ou um setor para outra unidade. */
export function MoveUnit({ type, id, unit, units }: { type: keyof typeof HINT; id: string; unit: string; units: Unit[] }) {
  const [state, action] = useActionState(moveUnit, null);
  return (
    <form action={action} className="space-y-2">
      <input type="hidden" name="type" value={type} />
      <input type="hidden" name="id" value={id} />
      <Field label="Unidade" htmlFor={`mover-${id}`} hint={HINT[type]}>
        <Select key={unit} id={`mover-${id}`} name="unit" defaultValue={unit}>{units.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}</Select>
      </Field>
      <SubmitButton variant="secondary">Mudar de unidade</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}
