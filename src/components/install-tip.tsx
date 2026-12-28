"use client";

import { useState, useSyncExternalStore } from "react";
import { buttonStyles } from "@/components/ui";

type InstallEvent = Event & { prompt: () => Promise<unknown>; userChoice: Promise<{ outcome: "accepted" | "dismissed" }> };
type Device = "" | "instalado" | "ios" | "android" | "computador";
const KEY = "p360-dica-instalar";
const noop = () => () => {};

// O navegador oferece a instalação uma vez, logo ao abrir. A moldura das telas carrega este arquivo
// em todas elas, então a oferta fica guardada até a pessoa chegar às Configurações.
let offer: InstallEvent | null = null;
const listeners = new Set<() => void>();
const keep = (e: InstallEvent | null) => {
  offer = e;
  listeners.forEach((l) => l());
};
if (typeof window !== "undefined") {
  addEventListener("beforeinstallprompt", (e) => {
    e.preventDefault();
    keep(e as InstallEvent);
  });
  addEventListener("appinstalled", () => keep(null));
}
const subscribe = (l: () => void) => {
  listeners.add(l);
  return () => void listeners.delete(l);
};

function device(): Device {
  if (matchMedia("(display-mode: standalone)").matches || (navigator as { standalone?: boolean }).standalone) return "instalado";
  // O iPad se apresenta como Mac; só ele tem tela de toque.
  if (/iPhone|iPad/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1)) return "ios";
  return /Android/.test(navigator.userAgent) ? "android" : "computador";
}

function useInstall() {
  const where = useSyncExternalStore(noop, device, () => "" as Device);
  const event = useSyncExternalStore(subscribe, () => offer, () => null);
  const install = async () => {
    if (!event) return false;
    await event.prompt();
    const { outcome } = await event.userChoice;
    keep(null); // cada oferta só pode ser usada uma vez
    return outcome === "accepted";
  };
  return { where, event, install };
}

const HOW: Record<Exclude<Device, "" | "instalado">, string> = {
  ios: "No Safari, toque em Compartilhar e depois em Adicionar à Tela de Início.",
  android: "No menu do navegador, toque em Instalar app ou Adicionar à tela inicial.",
  computador: "No Chrome ou no Edge, clique no ícone de instalar, no fim da barra de endereço.",
};

const dismissed = () => {
  try {
    return localStorage.getItem(KEY) !== null;
  } catch {
    return false;
  }
};

/** Ensina a pôr o Proclamai360 na tela inicial do celular. Some depois de dispensada. */
export function InstallTip() {
  const { where, event, install } = useInstall();
  const hidden = useSyncExternalStore(noop, dismissed, () => true);
  const [closed, setClosed] = useState(false);
  if (hidden || closed || (where !== "ios" && where !== "android")) return null;
  const dismiss = () => {
    setClosed(true);
    try {
      localStorage.setItem(KEY, "1");
    } catch {}
  };
  return (
    <section className="rounded-xl border border-line bg-surface p-4 text-sm">
      <p className="font-semibold">Instale o Proclamai360 no celular</p>
      <p className="mt-1 text-muted">{event ? "Ele fica na tela inicial, como qualquer aplicativo." : HOW[where]}</p>
      <div className="mt-3 flex gap-2">
        {event && <button type="button" className={buttonStyles.primary} onClick={() => install().then(dismiss)}>Instalar</button>}
        <button type="button" className={buttonStyles.ghost} onClick={dismiss}>Agora não</button>
      </div>
    </section>
  );
}

/** Instalação neste aparelho, sempre disponível nas Configurações e em Minha conta. */
export function InstallApp() {
  const { where, event, install } = useInstall();
  if (!where) return null;
  return (
    <div className="space-y-3">
      <p className="text-sm text-muted">
        {where === "instalado" ? "Você já está usando o aplicativo instalado." : event ? "Ele fica junto dos outros aplicativos e abre direto, sem digitar o endereço." : HOW[where]}
      </p>
      {event && where !== "instalado" && <button type="button" className={buttonStyles.primary} onClick={install}>Instalar neste aparelho</button>}
    </div>
  );
}

/** Só garante que este arquivo carregue cedo, para guardar a oferta do navegador. */
export function InstallListener() {
  return null;
}
