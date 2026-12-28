"use client";

import { useActionState } from "react";
import { assignJourney, moveJourney, placeInArk } from "./actions";
import type { Owner } from "./data";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Field, Select, Textarea } from "@/components/ui";
import { isOpen, TRAIL, type Step } from "@/lib/visitors";

export function StepForm({ id, step }: { id: string; step: Step }) {
  const [state, action, pending] = useActionState(moveJourney, null);
  const button = (value: string, label: string, style: keyof typeof buttonStyles, confirm?: string) => (
    <button name="step" value={value} disabled={pending} className={buttonStyles[style]} onClick={(e) => { if (confirm && !window.confirm(confirm)) e.preventDefault(); }}>{label}</button>
  );
  return (
    <form action={action} className="space-y-4">
      <input type="hidden" name="id" value={id} />
      <Field label="Anotação (opcional)" htmlFor="v-note" hint="O que conversaram, para quem continuar o cuidado.">
        <Textarea id="v-note" name="note" rows={2} maxLength={600} />
      </Field>
      <div className="flex flex-wrap items-center gap-2">
        {isOpen(step) ? (
          <>
            {button(TRAIL[step].next, TRAIL[step].done, "primary")}
            {button("", "Só guardar a anotação", "secondary")}
            {button("encerrado", "Não quis seguir", "ghost", "Encerrar a jornada desta pessoa?")}
          </>
        ) : (
          <>
            {button("conversa", "Reabrir a jornada", "primary")}
            {button("", "Só guardar a anotação", "secondary")}
          </>
        )}
      </div>
      <FormMessage state={state} />
    </form>
  );
}

export function OwnerForm({ id, owner, owners }: { id: string; owner: string | null; owners: Owner[] }) {
  const [state, action] = useActionState(assignJourney, null);
  return (
    <form action={action} className="space-y-3">
      <input type="hidden" name="id" value={id} />
      <Field label="Quem cuida" htmlFor="v-owner" hint="Para levar a pessoa a uma arca, escolha o líder dela.">
        {/* A chave refaz o campo quando a escolha muda no servidor. */}
        <Select key={owner ?? ""} id="v-owner" name="owner" defaultValue={owner ?? ""}>
          <option value="">Ninguém ainda</option>
          {owners.map((o) => <option key={o.user_id} value={o.user_id}>{o.full_name}{o.area ? ` (${o.area})` : ""}</option>)}
        </Select>
      </Field>
      <SubmitButton variant="secondary">Salvar</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

export function ArkForm({ person, arks }: { person: string; arks: { id: string; name: string }[] }) {
  const [state, action] = useActionState(placeInArk, null);
  return (
    <form action={action} className="space-y-3">
      <input type="hidden" name="person" value={person} />
      <Field label="Colocar em uma arca" htmlFor="v-ark">
        <Select id="v-ark" name="ark" required defaultValue={arks.length === 1 ? arks[0].id : ""}>
          <option value="" disabled>Escolha a arca</option>
          {arks.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
        </Select>
      </Field>
      <SubmitButton variant="secondary">Colocar na arca</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}
