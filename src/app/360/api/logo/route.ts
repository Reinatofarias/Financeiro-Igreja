import { createAdminClient } from "@/lib/supabase/admin";

const TYPES: Record<string, string> = { png: "image/png", jpg: "image/jpeg", webp: "image/webp" };

/** O logo da igreja para as páginas sem login e os e-mails. O bucket continua privado. */
export async function GET() {
  const admin = createAdminClient();
  const { data: org } = await admin.from("organizations").select("logo_path").order("created_at").limit(1).maybeSingle();
  const path = org?.logo_path as string | undefined;
  const type = path && TYPES[path.split(".").pop() ?? ""];
  if (!path || !type) return new Response(null, { status: 404 });
  const { data, error } = await admin.storage.from("identidade").download(path);
  if (error || !data) return new Response(null, { status: 404 });
  return new Response(await data.arrayBuffer(), { headers: { "content-type": type, "cache-control": "public, max-age=86400", "x-content-type-options": "nosniff" } });
}
