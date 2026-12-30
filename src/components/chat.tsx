import type { ChatMessage } from "@/lib/courses";

const format = (timeZone: string) => new Intl.DateTimeFormat("pt-BR", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit", timeZone });

/** A conversa entre o aluno e o professor em uma aula. `side` é quem está lendo, e `other` o nome de quem fala do outro lado. */
export function Chat({ messages, side, other, timezone }: { messages: ChatMessage[]; side: "team" | "student"; other: string; timezone: string }) {
  const when = format(timezone);
  return (
    <ul className="space-y-2">
      {messages.map((m, i) => {
        const mine = m.team === (side === "team");
        return (
          <li key={i} className={`flex ${mine ? "justify-end" : "justify-start"}`}>
            <div className={`max-w-[85%] rounded-2xl px-3.5 py-2.5 text-sm ${mine ? "bg-brand text-white" : "border border-line bg-bg"}`}>
              <p className={`text-xs ${mine ? "text-white/80" : "text-muted"}`}>{mine ? "Você" : other}, {when.format(new Date(m.at))}</p>
              <p className="mt-0.5 whitespace-pre-line break-words">{m.body}</p>
            </div>
          </li>
        );
      })}
    </ul>
  );
}
