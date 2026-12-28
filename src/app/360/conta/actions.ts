"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { z } from "zod";
import { getChurch } from "@/lib/auth/church";
import { friendlyError, type ActionState } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const schema = z.object({
  name: z.string().trim().min(2, "Informe o nome completo.").max(120),
  phone: z.string().trim().max(20).refine((v) => !v || /^\d{10,13}$/.test(v.replace(/\D/g, "")), "Informe o telefone com DDD, como (81) 98888-1234."),
  birth: z.union([z.literal(""), z.iso.date("Data de nascimento inválida.")]),
});

export async function saveMyData(_: ActionState, form: FormData): Promise<ActionState> {
  const church = await getChurch();
  if (!church) redirect("/360/login");
  const parsed = schema.safeParse({ name: form.get("name"), phone: form.get("phone"), birth: form.get("birth") });
  if (!parsed.success) return { ok: false, message: parsed.error.issues[0].message };
  const { name, phone, birth } = parsed.data;
  const supabase = await createClient();
  const { error } = await supabase.rpc("save_my_data", { p_org: church.org.id, p_name: name, p_phone: phone, p_birth: birth || null });
  if (error) return { ok: false, message: friendlyError(error) };
  revalidatePath("/", "layout"); // o nome aparece no topo do Proclamai360 e do financeiro
  return { ok: true, message: "Seus dados foram salvos." };
}
