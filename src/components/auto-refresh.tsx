"use client";

import { useRouter } from "next/navigation";
import { useEffect } from "react";

/** Atualiza a página sozinha enquanto ela está à vista. `awake` pede para a tela não apagar, onde o navegador permite. */
export function AutoRefresh({ seconds, awake }: { seconds: number; awake?: boolean }) {
  const router = useRouter();
  useEffect(() => {
    const update = () => { if (document.visibilityState === "visible") router.refresh(); };
    const keepAwake = () => { if (awake && document.visibilityState === "visible") navigator.wakeLock?.request("screen").catch(() => {}); };
    const seen = () => { update(); keepAwake(); };
    keepAwake();
    const timer = setInterval(update, seconds * 1000);
    document.addEventListener("visibilitychange", seen);
    return () => { clearInterval(timer); document.removeEventListener("visibilitychange", seen); };
  }, [router, seconds, awake]);
  return null;
}
