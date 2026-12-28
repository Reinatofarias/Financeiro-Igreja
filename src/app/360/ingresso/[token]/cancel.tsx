"use client";

import { useActionState } from "react";
import { cancelTicket } from "./actions";
import { FormMessage, SubmitButton } from "@/components/form";

export function CancelTicket({ token }: { token: string }) {
  const [state, action] = useActionState(cancelTicket, null);
  if (state?.ok) return <FormMessage state={state} />;
  return (
    <details>
      <summary className="min-h-8 cursor-pointer text-sm text-muted">Não vou mais poder ir</summary>
      <form action={action} className="mt-2 space-y-2">
        <input type="hidden" name="token" value={token} />
        <p className="text-sm text-muted">A sua vaga fica livre para outra pessoa e apagamos os seus dados deste evento.</p>
        <SubmitButton variant="secondary">Cancelar inscrição</SubmitButton>
        <FormMessage state={state} />
      </form>
    </details>
  );
}
