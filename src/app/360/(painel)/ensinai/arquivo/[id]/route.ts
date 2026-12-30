import { z } from "zod";
import { openLessonFile } from "@/lib/lesson-files";
import { createClient } from "@/lib/supabase/server";

/** O professor confere o arquivo que enviou. O RLS só devolve para a equipe do Ensinai. */
export async function GET(_: Request, { params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const supabase = await createClient();
  const { data } = z.uuid().safeParse(id).success ? await supabase.from("lesson_files").select("path").eq("id", id).maybeSingle() : { data: null };
  return openLessonFile(supabase, data);
}
