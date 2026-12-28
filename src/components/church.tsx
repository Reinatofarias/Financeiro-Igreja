"use client";

import { createContext, useContext, type ReactNode } from "react";
import type { Voice } from "@/lib/messages";

const Context = createContext<Voice>({ name: "", messages: {} });
/** O nome da igreja e as mensagens prontas, para os componentes do navegador. */
export const useVoice = () => useContext(Context);
export function ChurchVoice({ name, messages, children }: Voice & { children: ReactNode }) {
  return <Context value={{ name, messages }}>{children}</Context>;
}
