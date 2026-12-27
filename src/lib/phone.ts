/** "(81) 98888-1234" a partir dos números guardados no banco. */
export function formatPhone(digits: string | null | undefined): string {
  if (!digits) return "";
  const d = digits.length > 11 && digits.startsWith("55") ? digits.slice(2) : digits;
  const m = /^(\d{2})(\d{4,5})(\d{4})$/.exec(d);
  return m ? `(${m[1]}) ${m[2]}-${m[3]}` : digits;
}

/** Abre a conversa no WhatsApp, com a mensagem pronta quando houver. */
export function whatsappUrl(digits: string, text?: string): string {
  const full = digits.length <= 11 ? `55${digits}` : digits;
  return `https://wa.me/${full}${text ? `?text=${encodeURIComponent(text)}` : ""}`;
}
