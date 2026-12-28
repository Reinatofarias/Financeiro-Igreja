"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const schema = z.object({
  type: z.enum(["arca", "setor", "visitante", "encaminhamento", "entrada_kids", "categories", "ministries", "projects", "funds", "cost_centers", "payment_methods", "contacts", "donors", "financial_accounts"]),
  id: z.uuid(),
  to: z.enum(["/360/visitantes", "/financeiro/contas"]).optional(),
});
export type DeletableType = z.infer<typeof schema>["type"];
export type AfterDelete = z.infer<typeof schema>["to"];

/** Exclui um cadastro. Quem pode excluir o quê é conferido no banco, em delete_item. */
export async function deleteItem(_: ActionState, form: FormData): Promise<ActionState> {
  const p = schema.safeParse({ type: form.get("type"), id: form.get("id"), to: form.get("to") ?? undefined });
  if (!p.success) return { ok: false, message: "Cadastro inválido." };
  const { error } = await (await createClient()).rpc("delete_item", { p_type: p.data.type, p_id: p.data.id });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/", "layout");
  if (p.data.to) redirect(p.data.to);
  return { ok: true, message: "Excluído." };
}
