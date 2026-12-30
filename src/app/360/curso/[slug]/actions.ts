"use server";

import { redirect } from "next/navigation";
import { after } from "next/server";
import { z } from "zod";
import { friendlyError, type ActionState } from "@/lib/errors";
import { notifyTeachers } from "@/lib/ensinai-notices";
import { sendPush, type Device } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";

const schema = z.object({
  slug: z.string().max(80),
  name: z.string().trim().min(2, "Escreva o seu nome.").max(120, "O nome ficou longo demais."),
  phone: z.string().transform((v) => v.replace(/\D/g, "")).pipe(z.string().regex(/^\d{10,13}$/, "Confira o WhatsApp, com o DDD.")),
});

// Sem login. O banco confere se as inscrições estão abertas e não devolve o link de quem já era aluno.
export async function enroll(_: ActionState, form: FormData): Promise<ActionState> {
  if (form.get("site")) return { ok: false, message: "Não foi possível concluir a inscrição." }; // campo escondido que só robô preenche
  const p = schema.safeParse({ slug: form.get("slug"), name: form.get("name") ?? "", phone: form.get("phone") ?? "" });
  if (!p.success) return { ok: false, message: p.error.issues[0].message };
  const program = form.get("program") === "sim";
  const { data, error } = await createAdminClient().rpc(program ? "enroll_in_program" : "enroll_in_course", { p_slug: p.data.slug, p_name: p.data.name, p_phone: p.data.phone, p_consent: form.get("consent") === "on" });
  if (error) return { ok: false, message: friendlyError(error) };
  if (!data) return { ok: true, message: "Você já é aluno do Ensinai, e as aulas estão no seu portal. Abra pelo link que você recebeu. Se perdeu o link, peça de novo à equipe do Ensinai." };
  after(() => program ? notifyTeachers("ensinai_inscricao", { title: "Aluno novo na formação", body: "Abra para ver quem se inscreveu.", url: "/360/ensinai" }) : notifyTeam(p.data.slug));
  redirect(`/360/aluno/${data}?novo=1`);
}

async function notifyTeam(slug: string) {
  try {
    const { data, error } = await createAdminClient().rpc("course_notice_devices", { p_slug: slug });
    if (error) throw new Error(error.code);
    const items = (data as (Device & { id: string; title: string })[]).map(({ id, title, endpoint, p256dh, auth }) => ({
      device: { endpoint, p256dh, auth },
      message: { title: `Aluno novo em ${title}`, body: "Abra para ver quem se inscreveu.", url: `/360/ensinai/${id}` },
    }));
    await sendPush(items);
  } catch (e) {
    console.error("ensinai: aviso não enviado", (e as Error).message);
  }
}
