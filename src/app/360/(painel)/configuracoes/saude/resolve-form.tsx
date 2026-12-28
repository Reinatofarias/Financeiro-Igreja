"use client";

import { useActionState } from "react";
import { resolveErrors } from "./actions";
import { FormMessage, SubmitButton } from "@/components/form";

export function ResolveForm() {
  const [state, action] = useActionState(resolveErrors, null);
  return <form action={action} className="space-y-2"><SubmitButton variant="secondary">Marcar como resolvidos</SubmitButton><FormMessage state={state} /></form>;
}
