import { Anel } from "./anel";
export function Abertura({ titulo, children }: { titulo: string; children?: React.ReactNode }) {
  return (
    <section className="abertura">
      <Anel />
      <div className="largura"><h1>{titulo}</h1>{children}</div>
    </section>
  );
}
