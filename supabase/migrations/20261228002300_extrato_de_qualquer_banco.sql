-- Financeiro: extrato em CSV de qualquer banco e sugestão de categoria.

alter table public.statement_imports drop constraint statement_imports_source_check;
alter table public.statement_imports add constraint statement_imports_source_check
  check (source in ('mercado_pago_extrato', 'mercado_pago_liberacoes', 'ofx', 'mercado_pago_api', 'csv'));

-- Que categoria a igreja já deu a movimentos com este texto. Roda com o acesso de quem pergunta:
-- o texto do extrato traz nomes, e só quem concilia ou audita pode ler.
create function public.statement_category_history(p_org uuid)
returns table (description text, category_id uuid, uses bigint)
language sql stable set search_path = '' as $$
  select s.description, a.category_id, count(*)
  from public.statement_lines s
  join public.journal_lines l on l.entry_id = s.entry_id
  join public.ledger_accounts a on a.id = l.ledger_account_id
  join public.categories c on c.id = a.category_id
  where s.organization_id = p_org and s.status = 'conciliado' and s.description is not null
    -- A tarifa separada de um recebimento não é a escolha da pessoa.
    and c.kind = (case when s.net_cents > 0 then 'receita' else 'despesa' end)::public.category_kind
  group by 1, 2
  order by 3 desc
  limit 1000
$$;
revoke execute on function public.statement_category_history(uuid) from public, anon;
grant execute on function public.statement_category_history(uuid) to authenticated;
