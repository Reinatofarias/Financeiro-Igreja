-- Configurações: quem administra cria, renomeia, desativa e reativa arcas e setores.
-- O endereço (slug) nasce do nome e não muda ao renomear: links antigos e regras de Kids, Ensinai, Consolidação e Libertai continuam valendo.

create function app.new_slug(p_name text) returns text
language sql immutable set search_path = '' as $$
  select trim(both '-' from left(regexp_replace(
    translate(lower(trim(p_name)), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn'), '[^a-z0-9]+', '-', 'g'), 30))
$$;

create function public.save_group(p_org uuid, p_type text, p_id uuid, p_name text, p_description text default null, p_color text default null, p_for_leaders boolean default false)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_name text := trim(coalesce(p_name, ''));
  v_id uuid := p_id; v_base text; v_slug text; n integer := 1;
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if p_type is null or p_type not in ('setor', 'arca') then raise exception 'Escolha setor ou arca.'; end if;
  if length(v_name) not between 2 and 80 then raise exception 'Informe o nome.'; end if;
  if p_type = 'arca' and coalesce(p_color, '') !~ '^#[0-9a-f]{6}$' then raise exception 'Escolha a cor da arca.'; end if;
  if (p_type = 'setor' and exists (select 1 from public.sectors where organization_id = p_org and lower(name) = lower(v_name) and id is distinct from p_id))
    or (p_type = 'arca' and exists (select 1 from public.arks where organization_id = p_org and lower(name) = lower(v_name) and id is distinct from p_id)) then
    raise exception 'Já existe um cadastro com este nome. Se estiver desativado, use Reativar.';
  end if;

  if v_id is null then
    v_base := app.new_slug(v_name);
    if length(v_base) < 2 then v_base := p_type; end if;
    v_slug := v_base;
    while (p_type = 'setor' and exists (select 1 from public.sectors where organization_id = p_org and slug = v_slug))
      or (p_type = 'arca' and exists (select 1 from public.arks where organization_id = p_org and slug = v_slug)) loop
      n := n + 1; v_slug := v_base || '-' || n;
    end loop;
    if p_type = 'setor' then
      insert into public.sectors (organization_id, slug, name, description, sort)
      values (p_org, v_slug, v_name, nullif(trim(p_description), ''), (select coalesce(max(sort), 0) + 1 from public.sectors where organization_id = p_org)) returning id into v_id;
    else
      insert into public.arks (organization_id, slug, name, color, for_leaders, sort)
      values (p_org, v_slug, v_name, p_color, coalesce(p_for_leaders, false), (select coalesce(max(sort), 0) + 1 from public.arks where organization_id = p_org)) returning id into v_id;
    end if;
  else
    if p_type = 'setor' then
      update public.sectors set name = v_name, description = nullif(trim(p_description), '') where id = v_id and organization_id = p_org;
    else
      update public.arks set name = v_name, color = p_color, for_leaders = coalesce(p_for_leaders, false) where id = v_id and organization_id = p_org;
    end if;
    if not found then raise exception 'Cadastro não encontrado.'; end if;
  end if;
  return v_id;
end $$;

create function public.set_group_active(p_org uuid, p_type text, p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  if not p_active and exists (select 1 from public.access_grants g where g.organization_id = p_org and g.revoked_at is null
      and p_id = case p_type when 'setor' then g.sector_id when 'arca' then g.ark_id end) then
    raise exception 'Ainda há líder ou auxiliar aqui. Retire o acesso em Usuários e depois desative.';
  end if;
  if p_type = 'setor' then update public.sectors set is_active = p_active where id = p_id and organization_id = p_org;
  else update public.arks set is_active = p_active where id = p_id and organization_id = p_org and p_type = 'arca'; end if;
  if not found then raise exception 'Cadastro não encontrado.'; end if;
end $$;

revoke execute on function app.new_slug(text) from public, anon, authenticated;
revoke execute on function public.save_group(uuid, text, uuid, text, text, text, boolean), public.set_group_active(uuid, text, uuid, boolean) from public, anon;
grant execute on function public.save_group(uuid, text, uuid, text, text, text, boolean), public.set_group_active(uuid, text, uuid, boolean) to authenticated;
