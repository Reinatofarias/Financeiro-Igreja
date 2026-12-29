"use client";

import { useActionState } from "react";
import { useMayDelete } from "@/components/church";
import { FormMessage, SubmitButton } from "@/components/form";
import { deleteItem, type AfterDelete, type DeletableType } from "@/lib/delete-item";

/** Botão de excluir, sempre com confirmação. `name` completa o botão para quem usa leitor de tela. */
export function DeleteItem({ type, id, name, confirm, to, label = "Excluir" }: { type: DeletableType; id: string; name: string; confirm: string; to?: AfterDelete; label?: string }) {
  const [state, action] = useActionState(deleteItem, null);
  const mayDelete = useMayDelete();
  if (!mayDelete) return null;
  return (
    <form action={action} className="space-y-1">
      <input type="hidden" name="type" value={type} />
      <input type="hidden" name="id" value={id} />
      {to && <input type="hidden" name="to" value={to} />}
      <SubmitButton variant="ghost" confirm={confirm}>{label}<span className="sr-only"> {name}</span></SubmitButton>
      {!state?.ok && <FormMessage state={state} />}
    </form>
  );
}
