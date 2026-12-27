"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import { buttonStyles } from "@/components/ui";

type InstallEvent = Event & { prompt: () => Promise<unknown> };
const KEY = "p360-dica-instalar";
const noop = () => () => {};

// Só interessa no celular, fora do app instalado e enquanto a pessoa não dispensou.
function platform(): "" | "ios" | "android" {
  try {
    if (localStorage.getItem(KEY)) return "";
  } catch {}
  if (matchMedia("(display-mode: standalone)").matches || (navigator as { standalone?: boolean }).standalone) return "";
  if (/iPhone|iPad/.test(navigator.userAgent)) return "ios";
  return /Android/.test(navigator.userAgent) ? "android" : "";
}

/** Ensina a pôr o Proclamai360 na tela inicial do celular. */
export function InstallTip() {
  const device = useSyncExternalStore(noop, platform, () => "");
  const [event, setEvent] = useState<InstallEvent | null>(null);
  const [closed, setClosed] = useState(false);
  useEffect(() => {
    const keep = (e: Event) => {
      e.preventDefault();
      setEvent(e as InstallEvent);
    };
    addEventListener("beforeinstallprompt", keep);
    return () => removeEventListener("beforeinstallprompt", keep);
  }, []);
  if (!device || closed) return null;
  const dismiss = () => {
    setClosed(true);
    try {
      localStorage.setItem(KEY, "1");
    } catch {}
  };
  return (
    <section className="rounded-xl border border-line bg-surface p-4 text-sm">
      <p className="font-semibold">Instale o Proclamai360 no celular</p>
      <p className="mt-1 text-muted">
        {device === "ios"
          ? "No Safari, toque em Compartilhar e depois em Adicionar à Tela de Início."
          : event
            ? "Ele fica na tela inicial, como qualquer aplicativo."
            : "No menu do navegador, toque em Instalar app ou Adicionar à tela inicial."}
      </p>
      <div className="mt-3 flex gap-2">
        {event && <button type="button" className={buttonStyles.primary} onClick={() => event.prompt().then(dismiss)}>Instalar</button>}
        <button type="button" className={buttonStyles.ghost} onClick={dismiss}>Agora não</button>
      </div>
    </section>
  );
}
