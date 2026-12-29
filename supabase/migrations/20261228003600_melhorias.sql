-- Proclamai360: importar pessoas por planilha, relatório do mês para os pastores, aviso de erro ao administrador,
-- troca de escala pelo link, validade dos documentos dos eventos, resumo do extrato e busca única.

-- Sem acento e em minúsculas, para comparar nomes escritos de jeitos diferentes.
create function app.plain(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(trim(translate(lower(coalesce(p, '')), 'áàâãäéèêëíìîïóòôõöúùûüçñ', 'aaaaaeeeeiiiiooooouuuucn')), '\s+', ' ', 'g')
$$;

create function app.short_name(p text) returns text
language sql immutable set search_path = '' as $$
  select case when trim(p) ~ '\s' then regexp_replace(trim(p), '^(\S+)\s.*?(\S+)$', '\1 \2') else trim(p) end
$$;

create function app.has_words(p_text text, p_words text[]) returns boolean
language sql immutable set search_path = '' as $$
  select not exists (select 1 from unnest(p_words) w where position(w in app.plain(p_text)) = 0)
$$;

-- ---------------------------------------------------------------- importar pessoas por planilha
-- Como reconhecemos a mesma pessoa: o nome inteiro, ou o primeiro nome com o mesmo telefone ou e-mail (famílias dividem os dois).
create function app.person_keys(p_name text, p_phone text, p_email text) returns text[]
language sql immutable set search_path = '' as $$
  select array_remove(array[
    'n:' || app.plain(p_name),
    't:' || right(nullif(p_phone, ''), 8) || ':' || split_part(app.plain(p_name), ' ', 1),
    'e:' || nullif(p_email, '') || ':' || split_part(app.plain(p_name), ' ', 1)], null)
$$;

-- p_people: lista de {name, phone, email, birth, kind, guardian_name, guardian_phone, sector, ark}.
-- Com p_save falso só confere. Nos dois casos devolve a situação de cada linha: nova, repetida ou problema.
create function public.import_people(p_org uuid, p_people jsonb, p_consent boolean, p_save boolean)
returns table (line integer, status text, reason text)
language plpgsql volatile security definer set search_path = '' as $$
declare
  x jsonb; v_keys text[]; v_mine text[]; v_name text; v_phone text; v_email text; v_birth date; v_kind text;
  v_gname text; v_gphone text; v_sector uuid; v_ark uuid; v_id uuid; v_today date := app.org_today(p_org);
begin
  if not app.oversees(p_org) then raise exception 'Só administradores e pastores importam pessoas.' using errcode = '42501'; end if;
  if jsonb_typeof(p_people) is distinct from 'array' or jsonb_array_length(p_people) = 0 then raise exception 'A planilha está vazia.'; end if;
  if jsonb_array_length(p_people) > 1000 then raise exception 'Importe até 1.000 pessoas por vez.'; end if;
  if p_save and not coalesce(p_consent, false) then raise exception 'Confirme que as pessoas autorizaram o cadastro.'; end if;
  if p_save then perform pg_advisory_xact_lock(hashtext('import_people'), hashtext(p_org::text)); end if;
  select coalesce(array_agg(k), '{}') into v_keys
  from public.people p cross join lateral unnest(app.person_keys(p.full_name, p.phone, p.email)) k where p.organization_id = p_org;

  line := 0;
  for x in select value from jsonb_array_elements(p_people) loop
    line := line + 1; status := 'problema'; reason := null; v_birth := null;
    v_name := regexp_replace(trim(coalesce(x ->> 'name', '')), '\s+', ' ', 'g');
    v_phone := nullif(regexp_replace(coalesce(x ->> 'phone', ''), '\D', '', 'g'), '');
    v_email := nullif(lower(trim(coalesce(x ->> 'email', ''))), '');
    v_kind := coalesce(nullif(x ->> 'kind', ''), 'membro');
    v_gname := nullif(trim(coalesce(x ->> 'guardian_name', '')), '');
    v_gphone := nullif(regexp_replace(coalesce(x ->> 'guardian_phone', ''), '\D', '', 'g'), '');
    v_sector := nullif(x ->> 'sector', '')::uuid;
    v_ark := nullif(x ->> 'ark', '')::uuid;
    if coalesce(x ->> 'birth', '') ~ '^\d{4}-\d{2}-\d{2}$' then
      begin v_birth := (x ->> 'birth')::date; exception when others then v_birth := null; end;
    end if;
    if length(v_name) not between 2 and 120 then reason := 'Falta o nome.';
    elsif v_phone !~ '^\d{10,13}$' then reason := 'Confira o telefone, com o DDD.';
    elsif v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then reason := 'Confira o e-mail.';
    elsif coalesce(x ->> 'birth', '') <> '' and (v_birth is null or v_birth > v_today or v_birth <= '1900-01-01') then reason := 'Confira a data de nascimento.';
    elsif v_kind not in ('membro', 'congregado', 'visitante') then reason := 'O tipo precisa ser membro, congregado ou visitante.';
    elsif v_gphone !~ '^\d{10,13}$' then reason := 'Confira o telefone do responsável.';
    elsif v_birth > v_today - interval '12 years' and (v_gname is null or v_gphone is null) then reason := 'Criança precisa do nome e do telefone do responsável.';
    elsif v_sector is not null and not exists (select 1 from public.sectors s where s.id = v_sector and s.organization_id = p_org) then reason := 'Setor não encontrado.';
    elsif v_ark is not null and not exists (select 1 from public.arks a where a.id = v_ark and a.organization_id = p_org) then reason := 'Arca não encontrada.';
    else
      v_mine := app.person_keys(v_name, v_phone, v_email);
      if v_mine && v_keys then
        status := 'repetida'; reason := 'Já está no cadastro ou aparece antes na planilha.';
      else
        status := 'nova'; v_keys := v_keys || v_mine;
        if p_save then
          v_id := public.save_person(p_org, null, v_name, v_phone, v_email, v_birth, v_kind, v_gname, v_gphone, true, true, v_sector, null);
          if v_ark is not null then perform public.add_to_group(v_id, null, v_ark); end if;
        end if;
      end if;
    end if;
    return next;
  end loop;
end $$;

-- ---------------------------------------------------------------- relatório do mês
create function app.care_month(p_org uuid, p_start date) returns jsonb
language sql stable security definer set search_path = '' as $$
  with o as (select timezone as tz, p_start as a, (p_start + interval '1 month')::date as b from public.organizations where id = p_org),
  j as (select v.* from public.visitor_journeys v, o where v.organization_id = p_org and (v.created_at at time zone o.tz)::date >= o.a and (v.created_at at time zone o.tz)::date < o.b),
  m as (select x.* from public.ark_meetings x, o where x.organization_id = p_org and x.on_date >= o.a and x.on_date < o.b),
  t as (select a.* from public.ark_attendance a join m on m.id = a.meeting_id where a.present),
  r as (select rp.* from public.roster_people rp join public.rosters s on s.id = rp.roster_id, o where s.organization_id = p_org and s.on_date >= o.a and s.on_date < o.b),
  e as (select x.id from public.events x, o where x.organization_id = p_org and x.status = 'publicado' and (x.starts_at at time zone o.tz)::date >= o.a and (x.starts_at at time zone o.tz)::date < o.b),
  k as (select c.* from public.kid_checkins c, o where c.organization_id = p_org and c.on_date >= o.a and c.on_date < o.b)
  select jsonb_build_object(
    'visitors', (select count(*) from j),
    'contacted', (select count(*) from j where step <> 'boas_vindas'),
    'joined', (select count(*) from public.visitor_journeys v where v.organization_id = p_org and v.step = 'integrado' and (v.closed_at at time zone o.tz)::date >= o.a and (v.closed_at at time zone o.tz)::date < o.b),
    'meetings', (select count(*) from m),
    'presence', (select count(*) from t),
    'ark_visitors', (select count(*) from t where t.visitor) + (select coalesce(sum(m.extra_visitors), 0) from m),
    'prayers', (select count(*) from public.prayer_requests q where q.organization_id = p_org and (q.created_at at time zone o.tz)::date >= o.a and (q.created_at at time zone o.tz)::date < o.b),
    'answered', (select count(*) from public.prayer_requests q where q.organization_id = p_org and (q.answered_at at time zone o.tz)::date >= o.a and (q.answered_at at time zone o.tz)::date < o.b),
    'referrals', (select count(*) from public.sector_referrals q where q.organization_id = p_org and (q.created_at at time zone o.tz)::date >= o.a and (q.created_at at time zone o.tz)::date < o.b),
    'attended', (select count(*) from public.sector_referrals q where q.organization_id = p_org and q.status = 'concluido' and (q.closed_at at time zone o.tz)::date >= o.a and (q.closed_at at time zone o.tz)::date < o.b),
    'served', (select count(distinct person_id) from r where status = 'confirmado'),
    'refused', (select count(*) from r where status = 'recusado'),
    'events', (select count(*) from e),
    'registered', (select coalesce(sum(g.people), 0) from public.event_registrations g join e on e.id = g.event_id),
    'arrived', (select coalesce(sum(g.people), 0) from public.event_registrations g join e on e.id = g.event_id where g.checked_in_at is not null),
    'kids', (select count(distinct kid_id) from k),
    'kid_days', (select count(distinct on_date) from k))
  from o
$$;

create function public.pastor_report(p_org uuid, p_month date) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a date := date_trunc('month', p_month)::date; b date := (date_trunc('month', p_month) + interval '1 month')::date;
begin
  if a is null or not app.oversees(p_org) then raise exception 'Só administradores e pastores veem este relatório.' using errcode = '42501'; end if;
  return jsonb_build_object(
    'now', app.care_month(p_org, a),
    'before', app.care_month(p_org, (a - interval '1 month')::date),
    'arks', (select coalesce(jsonb_agg(jsonb_build_object('name', k.name, 'slug', k.slug, 'color', k.color, 'people', s.people, 'meetings', s.meetings, 'presence', s.presence, 'visitors', s.visitors) order by k.sort, k.name), '[]')
      from public.arks k cross join lateral (
        select (select count(*) from public.ark_people p where p.ark_id = k.id) as people,
          (select count(*) from public.ark_meetings m where m.ark_id = k.id and m.on_date >= a and m.on_date < b) as meetings,
          (select count(*) from public.ark_meetings m join public.ark_attendance t on t.meeting_id = m.id and t.present where m.ark_id = k.id and m.on_date >= a and m.on_date < b) as presence,
          (select count(*) from public.ark_meetings m join public.ark_attendance t on t.meeting_id = m.id and t.present and t.visitor where m.ark_id = k.id and m.on_date >= a and m.on_date < b)
            + (select coalesce(sum(m.extra_visitors), 0) from public.ark_meetings m where m.ark_id = k.id and m.on_date >= a and m.on_date < b) as visitors) s
      where k.organization_id = p_org and k.is_active),
    -- não foi a nenhum encontro da arca no mês, com pelo menos dois encontros registrados
    'absent', (select coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'name', z.full_name, 'phone', z.phone, 'ark', z.ark, 'times', z.times) order by z.times desc, z.full_name), '[]')
      from (select p.id, p.full_name, p.phone, k.name as ark, count(*) as times
        from public.ark_attendance t join public.ark_meetings m on m.id = t.meeting_id and m.on_date >= a and m.on_date < b
        join public.people p on p.id = t.person_id and p.is_active and p.kind <> 'visitante'
        join public.arks k on k.id = m.ark_id and k.is_active
        join public.ark_people ap on ap.ark_id = k.id and ap.person_id = p.id
        where m.organization_id = p_org group by p.id, k.name having count(*) >= 2 and not bool_or(t.present)) z),
    'waiting', (select coalesce(jsonb_agg(jsonb_build_object('name', w.name, 'slug', w.slug, 'total', w.total) order by w.total desc, w.name), '[]')
      from (select s.name, s.slug, count(*) as total from public.sector_referrals r join public.sectors s on s.id = r.sector_id
        where r.organization_id = p_org and r.closed_at is null group by s.id) w));
end $$;

-- ---------------------------------------------------------------- aviso de erro ao administrador
-- Uma linha por lugar e tipo de erro. Nada do que a pessoa digitou é guardado.
create table public.system_errors (
  organization_id uuid not null references public.organizations (id) on delete cascade,
  id uuid primary key default gen_random_uuid(),
  place text not null check (length(place) between 1 and 200),
  kind text not null check (length(kind) between 1 and 80),
  times integer not null default 1,
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  notified_at timestamptz,
  resolved_at timestamptz,
  unique (organization_id, place, kind)
);
alter table public.system_errors enable row level security;
revoke all on public.system_errors from anon, authenticated;
grant select on public.system_errors to authenticated;
create policy system_errors_select on public.system_errors for select to authenticated using (app.is_admin(organization_id));

-- Registra o erro e devolve os celulares dos administradores, no máximo um aviso a cada seis horas.
create function public.report_error(p_place text, p_kind text) returns table (endpoint text, p256dh text, auth text)
language plpgsql volatile security definer set search_path = '' as $$
declare v_org uuid; v_id uuid;
begin
  select o.id into v_org from public.organizations o order by o.created_at limit 1;
  if v_org is null then return; end if;
  insert into public.system_errors as s (organization_id, place, kind)
  values (v_org, left(coalesce(nullif(p_place, ''), 'sistema'), 200), left(coalesce(nullif(p_kind, ''), 'erro'), 80))
  on conflict (organization_id, place, kind) do update set times = s.times + 1, last_at = now(), resolved_at = null
  returning s.id into v_id;
  perform pg_advisory_xact_lock(hashtext('report_error'));
  if exists (select 1 from public.system_errors s where s.organization_id = v_org and s.notified_at > now() - interval '6 hours') then return; end if;
  update public.system_errors set notified_at = now() where id = v_id;
  return query select d.endpoint, d.p256dh, d.auth from public.push_devices d
    join public.memberships m on m.user_id = d.user_id and m.organization_id = v_org and m.is_active and m.role = 'admin';
end $$;

create function public.resolve_errors(p_org uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform app.require(p_org, array['admin']::public.member_role[]);
  update public.system_errors set resolved_at = now() where organization_id = p_org and resolved_at is null;
end $$;

-- ---------------------------------------------------------------- troca de escala pelo link
-- Sem chave estrangeira: duas ligações com people deixariam ambígua a leitura da escala com o nome da pessoa.
alter table public.roster_people add column suggested_id uuid;

-- Quem do setor pode ir no lugar: não está na escala e não avisou que não pode no dia.
create function app.roster_free(p_roster uuid) returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.full_name from public.rosters r
  join public.sector_people sp on sp.sector_id = r.sector_id
  join public.people p on p.id = sp.person_id and p.is_active
  where r.id = p_roster
    and not exists (select 1 from public.roster_people x where x.roster_id = r.id and x.person_id = p.id)
    and not exists (select 1 from public.people_unavailable u where u.person_id = p.id and u.on_date = r.on_date)
$$;

-- Só abre para quem respondeu que não pode. Mostra o primeiro e o último nome.
create function public.roster_swap(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'suggested', (select app.short_name(p.full_name) from public.people p where p.id = rp.suggested_id),
    'people', (select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', app.short_name(f.name)) order by f.name), '[]') from app.roster_free(r.id) f))
  from public.roster_people rp join public.rosters r on r.id = rp.roster_id
  where rp.token = p_token and rp.status = 'recusado' and r.on_date >= app.org_today(r.organization_id)
$$;

create function public.suggest_substitute(p_token uuid, p_person uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.roster_people rp set suggested_id = p_person
  from public.rosters r
  where r.id = rp.roster_id and rp.token = p_token and rp.status = 'recusado' and r.on_date >= app.org_today(r.organization_id)
    and exists (select 1 from app.roster_free(r.id) f where f.id = p_person);
  if not found then raise exception 'Esta pessoa não está mais disponível. Escolha outra.'; end if;
end $$;

-- O líder aprova: a pessoa indicada entra na mesma função e recebe o próprio link.
create function public.approve_substitute(p_id uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v public.roster_people; v_new uuid;
begin
  select * into v from public.roster_people where id = p_id for update;
  if v.id is null or not app.leads_sector(v.sector_id) then raise exception 'Você não cuida deste setor.' using errcode = '42501'; end if;
  if v.status <> 'recusado' or v.suggested_id is null then raise exception 'Esta troca não está mais aberta.'; end if;
  v_new := public.assign_roster(v.roster_id, v.role_id, v.suggested_id);
  update public.roster_people set suggested_id = null where id = p_id;
  return v_new;
end $$;

-- ---------------------------------------------------------------- CPF e RG só enquanto servem
-- Trinta dias depois do evento, o documento sai da inscrição. O resto fica, para o histórico.
create function public.expire_event_documents() returns integer
language plpgsql volatile security definer set search_path = '' as $$
declare n integer;
begin
  update public.event_registrations r set document = null, document_type = null
  from public.events e where e.id = r.event_id and r.document is not null and coalesce(e.ends_at, e.starts_at) < now() - interval '30 days';
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------- resumo do extrato
-- O mês do movimento mais recente da conta e o anterior. Movimento ignorado não entra.
create function public.statement_months(p_account uuid)
returns table (month date, income_cents bigint, expense_cents bigint, lines integer, pending integer)
language sql stable security invoker set search_path = '' as $$
  with last as (select date_trunc('month', max(s.posted_date))::date as m from public.statement_lines s where s.financial_account_id = p_account and s.status <> 'ignorado')
  select x.m, coalesce(sum(s.net_cents) filter (where s.net_cents > 0), 0)::bigint, coalesce(-sum(s.net_cents) filter (where s.net_cents < 0), 0)::bigint,
    count(s.id)::integer, (count(*) filter (where s.status = 'pendente'))::integer
  from last cross join lateral (values (last.m), ((last.m - interval '1 month')::date)) x (m)
  left join public.statement_lines s on s.financial_account_id = p_account and s.status <> 'ignorado' and s.posted_date >= x.m and s.posted_date < x.m + interval '1 month'
  where last.m is not null group by x.m order by x.m desc
$$;

-- ---------------------------------------------------------------- busca única
-- Com as permissões de quem procura: cada um acha só o que já pode abrir.
create function public.search_all(p_org uuid, p_q text)
returns table (kind text, ref text, title text, detail text)
language sql stable security invoker set search_path = '' as $$
  with q as (select string_to_array(app.plain(left(p_q, 60)), ' ') as words, regexp_replace(coalesce(p_q, ''), '\D', '', 'g') as digits
             where length(app.plain(p_q)) >= 2)
  (select 'pessoa', p.id::text, p.full_name, coalesce(p.phone, p.email) from public.people p, q
    where p.organization_id = p_org and (app.has_words(p.full_name, q.words) or (length(q.digits) >= 4 and p.phone like '%' || q.digits || '%') or (p_q like '%@%' and p.email like lower(trim(p_q)) || '%'))
    order by p.is_active desc, p.full_name limit 8)
  union all
  (select 'setor', s.slug, s.name, null from public.sectors s, q where s.organization_id = p_org and s.is_active and app.has_words(s.name, q.words) and app.leads_sector(s.id) order by s.sort limit 5)
  union all
  (select 'arca', a.slug, a.name, a.address from public.arks a, q where a.organization_id = p_org and a.is_active and app.has_words(a.name, q.words) and app.leads_ark(a.id) order by a.sort limit 5)
  union all
  (select 'evento', e.id::text, e.title, e.starts_at::text from public.events e, q where e.organization_id = p_org and app.has_words(e.title, q.words) order by e.starts_at desc limit 5)
  union all
  (select 'escala', r.id::text, r.title, r.on_date::text from public.rosters r, q where r.organization_id = p_org and app.has_words(r.title, q.words) order by r.on_date desc limit 5)
  union all
  (select 'curso', c.id::text, c.title, null from public.courses c, q where c.organization_id = p_org and app.has_words(c.title, q.words) order by c.title limit 5)
  union all
  (select 'lancamento', j.id::text, j.description, j.cash_date::text from public.journal_entries j, q
    where j.organization_id = p_org and (app.has_words(j.description, q.words) or j.number::text = trim(p_q)) order by j.cash_date desc, j.number desc limit 8)
$$;

-- ---------------------------------------------------------------- permissões
revoke execute on function app.plain(text), app.person_keys(text, text, text), app.care_month(uuid, date), app.roster_free(uuid), app.short_name(text), app.has_words(text, text[]),
  public.import_people(uuid, jsonb, boolean, boolean), public.pastor_report(uuid, date), public.report_error(text, text), public.resolve_errors(uuid),
  public.roster_swap(uuid), public.suggest_substitute(uuid, uuid), public.approve_substitute(uuid), public.expire_event_documents(),
  public.statement_months(uuid), public.search_all(uuid, text) from public, anon, authenticated;
grant execute on function app.plain(text), app.has_words(text, text[]),
  public.import_people(uuid, jsonb, boolean, boolean), public.pastor_report(uuid, date), public.resolve_errors(uuid), public.approve_substitute(uuid),
  public.statement_months(uuid), public.search_all(uuid, text) to authenticated;
grant execute on function public.roster_swap(uuid), public.suggest_substitute(uuid, uuid), public.report_error(text, text), public.expire_event_documents() to service_role;
