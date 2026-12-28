import { NextResponse, type NextRequest } from "next/server";
import { cronAuthorized } from "@/lib/cron";
import { syncAllIntegrations } from "@/lib/integrations/sync";

// Chamado pela Vercel uma vez por dia (vercel.json).
export const maxDuration = 60;
export const dynamic = "force-dynamic";

export async function GET(request: NextRequest) {
  if (!cronAuthorized(request)) return new NextResponse("Não autorizado", { status: 401 });
  const results = await syncAllIntegrations(45_000);
  return NextResponse.json({ integracoes: results.length, status: results.map((r) => r.status) });
}
