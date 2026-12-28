"use client";

import { useActionState, useState } from "react";
import { disableMfa } from "@/app/auth-actions";
import { MfaEnroll } from "@/app/360/mfa/mfa-forms";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles } from "@/components/ui";

export function TwoSteps({ active, required }: { active: boolean; required: boolean }) {
  const [enrolling, setEnrolling] = useState(false);
  const [state, action] = useActionState(disableMfa, null);
  if (active) {
    return (
      <form action={action} className="space-y-3">
        <p className="text-sm text-muted">Ativada. Ao entrar, você digita a senha e o código do aplicativo autenticador.{required && " Para quem administra o sistema, ela é obrigatória."}</p>
        {!required && <SubmitButton variant="secondary" confirm="Desativar? A entrada volta a pedir só a senha.">Desativar</SubmitButton>}
        <FormMessage state={state} />
      </form>
    );
  }
  if (enrolling) return <MfaEnroll next="conta" />;
  return (
    <div className="space-y-3">
      <p className="text-sm text-muted">Opcional. Além da senha, a entrada pede um código do seu celular, e ninguém entra só com a sua senha. É preciso ter um aplicativo autenticador, como o Google Authenticator.</p>
      <button type="button" className={buttonStyles.secondary} onClick={() => setEnrolling(true)}>Ativar</button>
    </div>
  );
}
