"use client";
import { Noto_Sans, Noto_Serif_Display } from "next/font/google";
import { useEffect, useMemo, useState } from "react";
import { textosDaArte, type TextosDaArte } from "@/lib/arte";
import { PLANO_ANO } from "@/lib/plano";
import { Icone } from "./icones";
import { useHoje } from "./leitura";

// As mesmas letras do template da arte. Sem a fonte reserva do Next: ela falha em aparelho sem Arial e derrubaria a arte.
const sans = Noto_Sans({ subsets: ["latin"], weight: ["600", "700"], preload: false, adjustFontFallback: false });
const serifa = Noto_Serif_Display({ subsets: ["latin"], weight: "500", style: "italic", preload: false, adjustFontFallback: false });
const SANS = sans.style.fontFamily;
const SERIFA = serifa.style.fontFamily;

const LARGURA = 1080;
const ALTURA = 1350;

/** Escreve no template os textos do dia. As posições são as do template de 1080 por 1350. */
async function desenhar(t: TextosDaArte): Promise<Blob> {
  const fundo = new Image();
  fundo.src = `/leitura/arte-${PLANO_ANO}.jpg`;
  await Promise.all([fundo.decode(), document.fonts.load(`600 40px ${SANS}`), document.fonts.load(`700 40px ${SANS}`), document.fonts.load(`italic 500 40px ${SERIFA}`)]);
  const tela = document.createElement("canvas");
  tela.width = LARGURA;
  tela.height = ALTURA;
  const c = tela.getContext("2d");
  if (!c) throw new Error("Este aparelho não desenha a arte.");
  c.drawImage(fundo, 0, 0, LARGURA, ALTURA);
  c.textAlign = "center";
  c.textBaseline = "alphabetic";
  const fonte = (estilo: string, familia: string, tam: number) => `${estilo} ${tam}px ${familia}`;
  /** Maior letra, até `tam`, em que todas as linhas cabem na largura. */
  const caber = (linhas: string[], estilo: string, familia: string, tam: number, largura: number) => {
    c.font = fonte(estilo, familia, tam);
    const maior = Math.max(...linhas.map((l) => c.measureText(l).width));
    return Math.min(tam, Math.floor((tam * largura) / maior));
  };
  const escrever = (texto: string, y: number, cor: string, estilo: string, familia: string, tam: number, largura = 830) => {
    c.font = fonte(estilo, familia, caber([texto], estilo, familia, tam, largura));
    c.fillStyle = cor;
    c.fillText(texto, LARGURA / 2, y);
  };
  // Tema comprido demais para ler no celular sai sem o "Despertar para".
  escrever(caber([t.tema], "600", SANS, 39, 830) < 31 ? t.temaCurto : t.tema, 690, "#ffffff", "600", SANS, 39);
  escrever(t.frase, 748, "#fbe3d2", "italic 500", SERIFA, 39);
  escrever(t.selo, 866, "#ffffff", "700", SANS, 38, 200);
  escrever(`Leitura de ${t.data}`, 944, "#b1161c", "600", SANS, 34);
  const tres = t.leituras.length > 2;
  const tam = caber(t.leituras, "700", SANS, tres ? 54 : 70, 820);
  const passo = tres ? 64 : 90;
  c.font = fonte("700", SANS, tam);
  c.fillStyle = "#2c0a0c";
  // Linhas centradas entre a data e o convite.
  t.leituras.forEach((l, i) => c.fillText(l, LARGURA / 2, 1074 + tam * 0.36 + (i - (t.leituras.length - 1) / 2) * passo));
  escrever("Separe alguns minutos e deixe Deus falar com você!", 1217, "#74392f", "600", SANS, 30);
  return new Promise((ok, erro) => tela.toBlob((b) => (b ? ok(b) : erro(new Error("A arte não foi gerada."))), "image/png"));
}

type Arte = { dia: number; blob: Blob; url: string };

export function ArteDoDia({ link }: { link: string }) {
  const hoje = useHoje();
  // Antes de o ano começar, já mostra a arte do primeiro dia.
  const dia = hoje ? Math.max(hoje, 1) : hoje === 0 ? 1 : undefined;
  const textos = useMemo(() => (dia ? textosDaArte(dia, link) : undefined), [dia, link]);
  const [arte, setArte] = useState<Arte>();
  const [aviso, setAviso] = useState("");

  useEffect(() => {
    if (!dia || !textos) return;
    let url = "";
    let valendo = true;
    desenhar(textos).then(
      (blob) => {
        if (!valendo) return;
        url = URL.createObjectURL(blob);
        setArte({ dia, blob, url });
      },
      () => { if (valendo) setAviso("Não deu para montar a arte neste aparelho. Atualize a página para tentar de novo."); },
    );
    return () => { valendo = false; if (url) URL.revokeObjectURL(url); };
  }, [dia, textos]);

  if (hoje === null) return null;
  const pronta = arte && arte.dia === dia ? arte : undefined;
  const nome = `leitura-${PLANO_ANO}-dia-${String(dia ?? 0).padStart(3, "0")}.png`;

  async function compartilhar() {
    if (!pronta || !textos) return;
    setAviso("");
    const arquivo = new File([pronta.blob], nome, { type: "image/png" });
    // No celular, o próprio aparelho abre a lista de conversas com a imagem junto.
    if (window.matchMedia("(pointer: coarse)").matches && navigator.canShare?.({ files: [arquivo] })) {
      try { await navigator.share({ files: [arquivo], text: textos.mensagem }); } catch (e) {
        if ((e as Error).name !== "AbortError") setAviso("O aparelho não abriu o compartilhamento. Baixe a arte e envie pelo WhatsApp.");
      }
      return;
    }
    // No computador, o WhatsApp não recebe imagem por link: a arte vai copiada, para colar na conversa.
    try {
      await navigator.clipboard.write([new ClipboardItem({ "image/png": pronta.blob })]);
      setAviso("Arte copiada. Escolha a conversa no WhatsApp e cole com Ctrl+V.");
    } catch {
      setAviso("Baixe a arte e anexe na conversa do WhatsApp.");
    }
    window.open(`https://wa.me/?text=${encodeURIComponent(textos.mensagem)}`, "_blank", "noopener");
  }

  return (
    <section className="arte">
      <div className="largura">
        <div className="arte-imagem" aria-busy={!pronta}>
          {/* eslint-disable-next-line @next/next/no-img-element -- imagem gerada no aparelho, sem endereço para otimizar */}
          {pronta && textos && <img src={pronta.url} width={LARGURA} height={ALTURA} alt={`Arte da leitura de ${textos.data}: ${textos.leituras.join(", ")}. ${textos.tema}.`} />}
        </div>
        <div>
          <h2>{hoje !== undefined && hoje < 1 ? "A arte do primeiro dia" : "A arte de hoje"}</h2>
          <p className="grande">Mande a leitura para a família, a arca e os amigos. A arte muda sozinha todos os dias.</p>
          <div className="acoes">
            <button type="button" className="botao" disabled={!pronta} onClick={compartilhar}><Icone nome="whatsapp" /> Compartilhar no WhatsApp</button>
            {pronta && <a className="botao contorno" href={pronta.url} download={nome}><Icone nome="baixar" /> Baixar a arte</a>}
          </div>
          <p className="form-aviso" role="status">{aviso}</p>
        </div>
      </div>
    </section>
  );
}
