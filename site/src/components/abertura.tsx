import Image from "next/image";
import { Anel } from "./anel";

export function Abertura({ titulo, foto, foco, children }: { titulo: React.ReactNode; foto?: string; foco?: string; children?: React.ReactNode }) {
  return (
    <section className="abertura" data-foto={!!foto}>
      <div className="largura">
        <div className="abertura-texto"><h1>{titulo}</h1>{children}</div>
        <div className="abertura-simbolo" aria-hidden>
          <Anel />
          {foto && <div><Image src={foto} alt="" fill preload sizes="(max-width: 900px) 60vw, 34rem" style={{ objectPosition: foco }} /></div>}
        </div>
      </div>
    </section>
  );
}
