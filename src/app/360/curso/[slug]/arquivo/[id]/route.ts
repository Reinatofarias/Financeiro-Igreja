import { z } from "zod";
import { openLessonFile } from "@/lib/lesson-files";
import { createAdminClient } from "@/lib/supabase/admin";

/** Arquivo de uma aula aberta a todos. */
export async function GET(_: Request, { params }: { params: Promise<{ slug: string; id: string }> }) {
  const p = z.object({ slug: z.string().max(80), id: z.uuid() }).safeParse(await params);
  const admin = createAdminClient();
  const { data } = p.success ? await admin.rpc("open_file", { p_slug: p.data.slug, p_file: p.data.id }) : { data: null };
  return openLessonFile(admin, data?.[0]);
}
