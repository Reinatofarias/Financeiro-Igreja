import { PeopleList } from "../people-list";
import { buttonStyles, ButtonLink, EmptyState, Input, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Pessoas" };
const PAGE = 50;

export default async function PessoasPage({ searchParams }: { searchParams: Promise<{ busca?: string; pagina?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const params = await searchParams;
  const search = String(params.busca ?? "").replace(/[%_\\]/g, "").trim().slice(0, 60);
  const page = Math.max(1, Math.trunc(Number(params.pagina)) || 1);
  const supabase = await createClient();
  let query = supabase.from("people").select("id, full_name, phone, kind, is_active", { count: "exact" }).eq("organization_id", me.org.id);
  if (search) query = query.ilike("full_name", `%${search}%`);
  const { data, count, error } = await query.order("is_active", { ascending: false }).order("full_name").order("id").range((page - 1) * PAGE, page * PAGE - 1);
  const pages = Math.ceil((count ?? 0) / PAGE);
  const link = (n: number) => `/360/pessoas?${new URLSearchParams({ ...(search && { busca: search }), pagina: String(n) })}`;
  return (
    <>
      <PageHeader
        title="Pessoas"
        description={me.oversees ? "O cadastro da igreja." : "As pessoas dos grupos que você cuida. Para cadastrar alguém novo, abra o setor ou a arca."}
        actions={me.oversees && <><ButtonLink href="/360/pessoas/nova">Cadastrar pessoa</ButtonLink><ButtonLink href="/360/pessoas/importar" variant="secondary">Importar planilha</ButtonLink></>}
      />
      <form className="flex gap-2" role="search">
        <Input name="busca" type="search" defaultValue={search} placeholder="Buscar pelo nome" aria-label="Buscar pelo nome" />
        <button className={buttonStyles.secondary}>Buscar</button>
      </form>
      {error || !data?.length ? (
        <EmptyState title={error ? "Não foi possível carregar as pessoas." : search ? "Ninguém encontrado com esse nome." : "Ninguém cadastrado ainda."} />
      ) : (
        <>
          <PeopleList people={data} />
          {pages > 1 && (
            <nav aria-label="Páginas" className="flex items-center justify-between gap-3 text-sm">
              {page > 1 ? <ButtonLink href={link(page - 1)} variant="secondary">Anterior</ButtonLink> : <span />}
              <span className="text-muted">Página {page} de {pages}</span>
              {page < pages ? <ButtonLink href={link(page + 1)} variant="secondary">Próxima</ButtonLink> : <span />}
            </nav>
          )}
        </>
      )}
    </>
  );
}
