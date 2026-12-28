import type { Instrumentation } from "next";

declare global {
  /** Para avisar de um erro de banco sem levar código do servidor ao navegador (ver lib/errors.ts). */
  var reportSystemError: ((place: string, kind: string) => void) | undefined;
}

export async function register() {
  if (process.env.NEXT_RUNTIME !== "nodejs") return;
  const [{ after }, { reportError }] = await Promise.all([import("next/server"), import("@/lib/report-error")]);
  globalThis.reportSystemError = (place, kind) => {
    try { after(() => reportError(place, kind)); } catch { void reportError(place, kind); }
  };
}

// Só o lugar e o tipo do erro: a mensagem pode trazer dados de alguém.
export const onRequestError: Instrumentation.onRequestError = async (error, _request, context) => {
  if (process.env.NEXT_RUNTIME !== "nodejs") return;
  const [{ reportError }, { cleanRoute }] = await Promise.all([import("@/lib/report-error"), import("@/lib/places")]);
  await reportError(cleanRoute(context.routePath), error instanceof Error ? error.name : "Error");
};
