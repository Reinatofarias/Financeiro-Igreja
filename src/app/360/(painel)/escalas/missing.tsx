import { Notice } from "@/components/ui";

export function MissingTables() {
  return (
    <Notice>
      Falta atualizar o banco de dados para usar as escalas. No Supabase, rode o arquivo <strong>20261228001300_proclamai360_escalas.sql</strong> no SQL Editor. O resto do sistema continua funcionando.
    </Notice>
  );
}
