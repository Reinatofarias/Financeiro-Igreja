import { createAdminClient } from "@/lib/supabase/admin";

/** Próximos eventos publicados, para a agenda do site. Só o que já é público: nada de inscritos. */
export async function GET() {
  const { data, error } = await createAdminClient().rpc("public_events");
  if (error) {
    console.error("eventos do site indisponíveis", error.code);
    return Response.json({ error: "indisponível" }, { status: 503 });
  }
  return Response.json(data);
}
