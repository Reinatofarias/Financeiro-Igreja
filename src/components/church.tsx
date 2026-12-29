"use client";

import { createContext, useContext, type ReactNode } from "react";
import type { Voice } from "@/lib/messages";

const Context = createContext<Voice>({ name: "", messages: {} });
/** O nome da igreja e as mensagens prontas, para os componentes do navegador. */
export const useVoice = () => useContext(Context);
const MayDelete = createContext(true);
/** O pastor auxiliar acompanha tudo, mas não exclui. O banco também recusa. */
export const useMayDelete = () => useContext(MayDelete);
export const MayDeleteProvider = ({ value, children }: { value: boolean; children: ReactNode }) => <MayDelete value={value}>{children}</MayDelete>;
export function ChurchVoice({ name, messages, children }: Voice & { children: ReactNode }) {
  return <Context value={{ name, messages }}>{children}</Context>;
}
