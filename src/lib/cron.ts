import "server-only";
import { timingSafeEqual } from "node:crypto";

/** A Vercel manda o CRON_SECRET no cabeçalho das tarefas do vercel.json. */
export function cronAuthorized(request: Request): boolean {
  const secret = process.env.CRON_SECRET;
  if (!secret || secret.length < 16) return false;
  const got = Buffer.from(request.headers.get("authorization") ?? "");
  const want = Buffer.from(`Bearer ${secret}`);
  return got.length === want.length && timingSafeEqual(got, want);
}
