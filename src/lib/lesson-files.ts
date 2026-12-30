import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";

/** Leva ao arquivo da aula por um endereço que vence. Quem chama já conferiu a permissão no banco. */
export async function openLessonFile(client: SupabaseClient, file: { path: string } | null | undefined): Promise<Response> {
  const none = (status: number, text: string) => new Response(text, { status, headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "no-store" } });
  if (!file) return none(404, "Arquivo não encontrado.");
  // O áudio pede partes do arquivo enquanto toca, então o endereço dele dura mais.
  const { data, error } = await client.storage.from("aulas").createSignedUrl(file.path, file.path.endsWith(".pdf") ? 300 : 4 * 3600);
  if (error) {
    console.error("arquivo da aula indisponível", error.message);
    return none(503, "Não foi possível abrir o arquivo agora. Tente de novo.");
  }
  return new Response(null, { status: 302, headers: { location: data.signedUrl, "cache-control": "no-store", "referrer-policy": "no-referrer" } });
}
