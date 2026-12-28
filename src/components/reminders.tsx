"use client";

import { useEffect, useState, type ReactNode } from "react";
import { deviceOn, reminderKey, removeDevice, saveDevice } from "@/app/360/lembretes/actions";
import { rosterDeviceOn, rosterKey, removeRosterDevice, saveRosterDevice } from "@/app/360/escala/[token]/reminder-actions";
import { kidDeviceOn, kidKey, removeKidDevice, saveKidDevice } from "@/app/360/familia/[token]/actions";
import { buttonStyles, Card } from "@/components/ui";

type State = "checking" | "off" | "on" | "blocked" | "install" | "unsupported";
const WORKER = "/360/avisos.js";
const SCOPE = "/360/";

const bytes = (key: string) => Uint8Array.from(atob(key.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));

type Saved = { ok: true } | { ok: false; message: string };
/** De quem são os avisos: da conta que entrou ou da pessoa do link da escala. */
type Api = {
  key: () => Promise<string | null>;
  isOn: (endpoint: string) => Promise<boolean>;
  save: (device: unknown) => Promise<Saved>;
  remove: (endpoint: string) => Promise<Saved>;
};

async function current(api: Api): Promise<State> {
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
    // No iPhone, os avisos só existem para o aplicativo instalado na tela de início.
    return /iPhone|iPad/.test(navigator.userAgent) || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1) ? "install" : "unsupported";
  }
  if (Notification.permission === "denied") return "blocked";
  const subscription = await (await navigator.serviceWorker.getRegistration(SCOPE))?.pushManager.getSubscription();
  return subscription && Notification.permission === "granted" && (await api.isOn(subscription.endpoint)) ? "on" : "off";
}

/** Liga e desliga os avisos neste aparelho. */
function useReminders(api: Api) {
  const [state, setState] = useState<State>("checking");
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  useEffect(() => {
    current(api).then(setState, () => setState("unsupported"));
  }, [api]);

  async function turnOn() {
    setBusy(true);
    setMessage("");
    try {
      // A permissão vem primeiro: o iPhone só pergunta logo depois do toque.
      if ((await Notification.requestPermission()) !== "granted") {
        setState(await current(api));
        return;
      }
      const key = await api.key();
      if (!key) throw new Error("sem chave");
      await navigator.serviceWorker.register(WORKER, { scope: SCOPE });
      const registration = await ready();
      const subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(key) });
      const { endpoint, keys } = subscription.toJSON();
      const saved = await api.save({ endpoint, p256dh: keys?.p256dh, auth: keys?.auth });
      if (!saved.ok) {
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
        const removed = await api.remove(subscription.endpoint);
        if (!removed.ok) {
          setMessage(removed.message);
          return;
        }
        // A inscrição do navegador fica: a mesma pode servir à conta e à escala.
      }
      setState("off");
    } catch {
      setMessage("Não foi possível desativar agora. Tente de novo em instantes.");
    } finally {
      setBusy(false);
    }
  }

  return { state, busy, message, turnOn, turnOff };
}

const ACCOUNT: Api = { key: reminderKey, isOn: deviceOn, save: saveDevice, remove: removeDevice };

/** Lembretes de quem tem login. `quiet` some quando já está ligado ou não há o que fazer. */
export function Reminders({ quiet = false }: { quiet?: boolean }) {
  const { state, busy, message, turnOn, turnOff } = useReminders(ACCOUNT);
  if (state === "checking" || (quiet && (state === "on" || state === "unsupported"))) return null;
  const text: Record<Exclude<State, "checking">, string> = {
    off: "O Proclamai360 avisa neste aparelho quando houver algo para você fazer: um visitante, a sua arca, uma escala, um evento ou uma conta a pagar.",
    on: "Ativados neste aparelho. A maioria dos avisos chega de manhã, e alguns chegam na hora.",
    blocked: "Os avisos estão bloqueados neste aparelho. Libere as notificações deste site nas configurações do navegador e volte aqui.",
    install: "No iPhone e no iPad, primeiro instale o aplicativo: no Safari, toque em Compartilhar e em Adicionar à Tela de Início. Depois abra por lá e ative os lembretes.",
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
  return quiet ? <Card title="Lembretes no celular">{body}</Card> : body;
}

const LINKS = {
  escala: { key: rosterKey, isOn: rosterDeviceOn, save: saveRosterDevice, remove: removeRosterDevice, on: "Avisos ativados: chegam na véspera de cada escala sua." },
  kids: { key: kidKey, isOn: kidDeviceOn, save: saveKidDevice, remove: removeKidDevice, on: "Avisos ativados neste celular." },
};

/** Avisos de quem abre um link pessoal, sem login. No iPhone o navegador não recebe avisos, e aparece `fallback`. */
export function LinkReminders({ token, kind, fallback = null }: { token: string; kind: keyof typeof LINKS; fallback?: ReactNode }) {
  const link = LINKS[kind];
  const [api] = useState<Api>(() => ({
    key: () => link.key(token),
    isOn: (endpoint) => link.isOn(token, endpoint),
    save: (device) => link.save(token, device),
    remove: (endpoint) => link.remove(token, endpoint),
  }));
  const { state, busy, message, turnOn, turnOff } = useReminders(api);
  if (state === "checking") return null;
  if (state === "install" || state === "unsupported") return fallback;
  return (
    <div className="space-y-2">
      {state === "off" && <button type="button" className={`${buttonStyles.secondary} w-full`} disabled={busy} onClick={turnOn}>{busy ? "Ativando…" : "Me avisar neste celular"}</button>}
      {state === "on" && (
        <p className="text-sm text-muted">
          {link.on}{" "}
          <button type="button" className="min-h-10 font-medium text-brand underline" disabled={busy} onClick={turnOff}>Desativar</button>
        </p>
      )}
      {state === "blocked" && <><p className="text-sm text-muted">Os avisos deste site estão bloqueados no seu navegador.</p>{fallback}</>}
      {message && <p role="alert" className="text-sm text-expense">{message}</p>}
    </div>
  );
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
