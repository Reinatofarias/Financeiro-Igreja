import { AuthCard } from "@/components/auth-card";
import { ButtonLink } from "@/components/ui";

export default function NotFound() {
  return (
    <AuthCard title="Página não encontrada" subtitle="O endereço mudou ou esta área não faz parte do seu acesso.">
      <ButtonLink href="/360/painel">Ir para o início</ButtonLink>
    </AuthCard>
  );
}
