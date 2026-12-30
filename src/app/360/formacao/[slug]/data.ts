import "server-only";
import { cache } from "react";
import type { ProgramWithCourses } from "@/lib/courses";
import { createAdminClient } from "@/lib/supabase/admin";

export const getPublicProgram = cache(async (slug: string): Promise<ProgramWithCourses | null> => {
  const { data, error } = await createAdminClient().rpc("program_by_slug", { p_slug: slug });
  if (error) console.error("formação indisponível", error.code);
  return data as ProgramWithCourses | null;
});
