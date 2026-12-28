"use client";

import { useEffect, useState } from "react";
import { reminderKey, removeDevice, saveDevice } from "@/app/360/lembretes/actions";
import { buttonStyles, Card } from "@/components/ui";

type State = "checking" | "off" | "on" | "blocked" | "install" | "unsupported";
const WORKER = "/360/avisos.js";
const SCOPE = "/360/";

const bytes = (key: string) => Uint8Array.from(atob(key.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));

async function current(): Promise<State> {
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
    // No iPhone, os avisos só existem para o aplicativo instalado na tela de início.
    return /iPhone|iPad/.test(navigator.userAgent) ? "install" : "unsupported";
  }
  if (Notification.permission === "denied") return "blocked";
  const subscription = await (await navigator.serviceWorker.getRegistration(SCOPE))?.pushManager.getSubscription();
  return subscription && Notification.permission === "granted" ? "on" : "off";
}

/** Liga e desliga os lembretes neste celular. `quiet` some quando já está ligado ou não há o que fazer. */
export function Reminders({ quiet = false }: { quiet?: boolean }) {
  const [state, setState] = useState<State>("checking");
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  useEffect(() => {
    current().then(setState, () => setState("unsupported"));
  }, []);

  async function turnOn() {
    setBusy(true);
    setMessage("");
    try {
      // A permissão vem primeiro: o iPhone só pergunta logo depois do toque.
      if ((await Notification.requestPermission()) !== "granted") {
        setState(await current());
        return;
      }
      const key = await reminderKey();
      if (!key) throw new Error("sem chave");
      await navigator.serviceWorker.register(WORKER, { scope: SCOPE });
      const registration = await ready();
      const subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(key) });
      const { endpoint, keys } = subscription.toJSON();
      const saved = await saveDevice({ endpoint, p256dh: keys?.p256dh, auth: keys?.auth });
      if (!saved.ok) {
        await subscription.unsubscribe();
        setMessage(saved.message);
        return;
      }
      setState("on");
    } catch {
      setMessage("Não foi possível ativar agora. Tente de novo em instantes.");
    } finally {
      setBusy(false);
    }
  }

  async function turnOff() {
    setBusy(true);
    setMessage("");
    try {
      const subscription = await (await navigator.serviceWorker.getRegistration(SCOPE))?.pushManager.getSubscription();
      if (subscription) {
        const removed = await removeDevice(subscription.endpoint);
        if (!removed.ok) {
          setMessage(removed.message);
          return;
        }
        await subscription.unsubscribe();
      }
      setState("off");
    } catch {
      setMessage("Não foi possível desativar agora. Tente de novo em instantes.");
    } finally {
      setBusy(false);
    }
  }

  if (state === "checking" || (quiet && (state === "on" || state === "unsupported"))) return null;
  const text: Record<Exclude<State, "checking">, string> = {
    off: "O Proclamai360 avisa neste aparelho no dia da arca, para você chamar os visitantes, e no dia seguinte, para mandar mensagem a quem veio.",
    on: "Ativados neste aparelho. Os avisos chegam de manhã, no dia da arca e no dia seguinte.",
    blocked: "Os avisos estão bloqueados neste aparelho. Libere as notificações deste site nas configurações do navegador e volte aqui.",
    install: "No iPhone, primeiro instale o aplicativo: no Safari, toque em Compartilhar e em Adicionar à Tela de Início. Depois abra por lá e ative os lembretes.",
    unsupported: "Este navegador não recebe lembretes. Tente pelo Chrome ou pelo Safari do celular.",
  };
  const body = (
    <div className="space-y-3">
      <p className="text-sm text-muted">{text[state]}</p>
      {state === "off" && <button type="button" className={buttonStyles.primary} disabled={busy} onClick={turnOn}>{busy ? "Ativando…" : "Ativar lembretes"}</button>}
      {state === "on" && <button type="button" className={buttonStyles.secondary} disabled={busy} onClick={turnOff}>{busy ? "Desativando…" : "Desativar neste aparelho"}</button>}
      {message && <p role="alert" className="text-sm text-expense">{message}</p>}
    </div>
  );
  return quiet ? <Card title="Lembretes da arca no celular">{body}</Card> : body;
}

/** O registro só aceita avisos depois de ativo; `serviceWorker.ready` não serve porque depende da página atual. */
async function ready(): Promise<ServiceWorkerRegistration> {
  for (let i = 0; i < 50; i++) {
    const registration = await navigator.serviceWorker.getRegistration(SCOPE);
    if (registration?.active) return registration;
    await new Promise((r) => setTimeout(r, 100));
  }
  throw new Error("aviso não ativou");
}
