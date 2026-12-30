import { z } from "zod";
import { openLessonFile } from "@/lib/lesson-files";
import { createAdminClient } from "@/lib/supabase/admin";

/** Arquivo de uma aula liberada para o dono do link. */
export async function GET(_: Request, { params }: { params: Promise<{ token: string; id: string }> }) {
  const p = z.object({ token: z.uuid(), id: z.uuid() }).safeParse(await params);
  const admin = createAdminClient();
  const { data } = p.success ? await admin.rpc("student_file", { p_token: p.data.token, p_file: p.data.id }) : { data: null };
  return openLessonFile(admin, data?.[0]);
}
