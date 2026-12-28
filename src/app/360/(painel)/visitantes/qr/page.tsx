import { getChurchInfo } from "@/lib/church-server";
import { PrintButton } from "@/components/print-button";
import { buttonStyles, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";

export const metadata = { title: "QR code do cadastro" };

// O endereço do QR code não muda, por isso a imagem é um arquivo pronto (public/360/visitante-qr.*).
export default async function QrPage() {
  await requireChurch();
  const church = await getChurchInfo();
  return (
    <>
      <div className="no-print">
        <PageHeader
          title="QR code do cadastro"
          description="Imprima e deixe na entrada, ou mostre no telão. Quem visita aponta a câmera e se cadastra."
          actions={<><PrintButton /><a href="/360/visitante-qr.png" download="qr-code-visitante-proclamai.png" className={buttonStyles.secondary}>Baixar só o QR code</a></>}
        />
      </div>
      <section className="print-sheet mx-auto flex w-full max-w-lg flex-col items-center rounded-2xl border border-line bg-white px-6 py-12 text-center">
        {/* eslint-disable-next-line @next/next/no-img-element -- SVG próprio */}
        <img src={church.logo ?? "/360/brand/simbolo-360.svg"} alt="" width={88} height={88} className="h-22 w-auto" />
        <h2 className="mt-6 text-3xl font-semibold tracking-tight text-brand">Que bom ter você aqui!</h2>
        <p className="mt-3 text-lg">É a sua primeira vez? Aponte a câmera do celular e conte para a gente.</p>
        {/* eslint-disable-next-line @next/next/no-img-element -- SVG próprio */}
        <img src="/360/visitante-qr.svg" alt="QR code que abre comunidadeproclamai.com.br/visitante" width={320} height={320} className="mt-8 w-72" />
        <p className="mt-6 font-medium">comunidadeproclamai.com.br/visitante</p>
        <p className="mt-1 text-sm text-muted">{church.name}</p>
      </section>
    </>
  );
}
