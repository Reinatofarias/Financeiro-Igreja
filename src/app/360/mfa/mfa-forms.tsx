"use client";

import { useActionState, useEffect, useState } from "react";
import { startMfaEnroll, verifyMfa, type EnrollState } from "@/app/auth-actions";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Field, Input } from "@/components/ui";

function CodeForm({ factorId, next }: { factorId: string; next?: "conta" }) {
  const [state, action] = useActionState(verifyMfa, null);
  return (
    <form action={action} className="flex flex-col gap-4">
      <input type="hidden" name="factorId" value={factorId} />
      {next && <input type="hidden" name="next" value={next} />}
      <Field label="Código" htmlFor="code">
        <Input id="code" name="code" inputMode="numeric" autoComplete="one-time-code" pattern="[0-9 ]{6,7}" maxLength={7} required autoFocus />
      </Field>
      <FormMessage state={state} />
      <SubmitButton>Confirmar</SubmitButton>
    </form>
  );
}

export function MfaVerify({ factorId }: { factorId: string }) {
  return <CodeForm factorId={factorId} />;
}

export function MfaEnroll({ next }: { next?: "conta" }) {
  const [enroll, setEnroll] = useState<EnrollState | undefined>(undefined);
  const [copied, setCopied] = useState(false);
  useEffect(() => {
    startMfaEnroll().then(setEnroll);
  }, []);
  if (enroll === undefined) return <p className="text-sm text-muted">Gerando o código…</p>;
  if (enroll === null) return <p className="text-sm text-expense">Não foi possível iniciar a ativação. Recarregue a página.</p>;
  return (
    <div className="flex flex-col gap-4">
      <ol className="list-decimal space-y-1 pl-5 text-sm">
        <li>
          <span className="sm:hidden">Toque em Abrir no autenticador. Se nada abrir, copie a chave e cole no aplicativo, em Adicionar conta.</span>
          <span className="hidden sm:inline">Abra o aplicativo autenticador no celular e escaneie o QR code.</span>
        </li>
        <li>Digite aqui o código de 6 números que aparecer.</li>
      </ol>
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src={enroll.qr} alt="QR code para o aplicativo autenticador" className="mx-auto hidden h-48 w-48 rounded border border-line bg-white p-2 sm:block" />
      <a href={enroll.uri} className={`${buttonStyles.primary} sm:hidden`}>Abrir no autenticador</a>
      <p className="break-all rounded bg-bg p-2 text-center font-mono text-xs">{enroll.secret}</p>
      <button type="button" className={buttonStyles.secondary} onClick={() => navigator.clipboard.writeText(enroll.secret).then(() => setCopied(true), () => setCopied(false))}>{copied ? "Chave copiada" : "Copiar a chave"}</button>
      <CodeForm factorId={enroll.factorId} next={next} />
    </div>
  );
}
