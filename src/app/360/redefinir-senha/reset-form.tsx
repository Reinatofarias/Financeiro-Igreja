"use client";

import { useActionState } from "react";
import { updatePassword } from "@/app/auth-actions";
import { FormMessage, SubmitButton } from "@/components/form";
import { Field, Input } from "@/components/ui";

export function ResetPasswordForm({ needsCode }: { needsCode: boolean }) {
  const [state, action] = useActionState(updatePassword, null);
  return (
    <form action={action} className="flex flex-col gap-4">
      <Field label="Nova senha" htmlFor="password">
        <Input id="password" name="password" type="password" autoComplete="new-password" minLength={10} required />
      </Field>
      <Field label="Repita a senha" htmlFor="confirm">
        <Input id="confirm" name="confirm" type="password" autoComplete="new-password" minLength={10} required />
      </Field>
      {needsCode && (
        <Field label="Código do aplicativo autenticador" htmlFor="code">
          <Input id="code" name="code" inputMode="numeric" autoComplete="one-time-code" pattern="[0-9 ]{6,7}" maxLength={7} required />
        </Field>
      )}
      <FormMessage state={state} />
      <SubmitButton>Salvar senha</SubmitButton>
    </form>
  );
}
