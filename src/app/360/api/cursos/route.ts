import { createAdminClient } from "@/lib/supabase/admin";

/** Cursos publicados, para a página do Ensinai no site. Nada de alunos. */
export async function GET() {
  const { data, error } = await createAdminClient().rpc("public_courses");
  if (error) {
    console.error("cursos do site indisponíveis", error.code);
    return Response.json({ error: "indisponível" }, { status: 503 });
  }
  return Response.json(data);
}
