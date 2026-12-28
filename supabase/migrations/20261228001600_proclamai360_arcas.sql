-- Proclamai360 · Etapa 3: arcas.
-- O líder registra o encontro pelo celular: quem veio, quem faltou e os visitantes. Cada um vê só a sua arca.

-- ---------------------------------------------------------------- tabelas
create table public.ark_meetings (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  ark_id uuid not null,
  on_date date not null,
  topic text check (length(topic) <= 120),
  notes text check (length(notes) <= 1000),
  extra_visitors smallint not null default 0 check (extra_visitors between 0 and 200),  -- visitantes sem cadastro
  created_at timestamptz not null default now(),
  created_by uuid references auth.users (id) on delete set null,
  unique (ark_id, on_date),
  unique (ark_id, id),
  foreign key (organization_id, ark_id) references public.arks (organization_id, id) on delete cascade
);
create index ark_meetings_date_idx on public.ark_meetings (organization_id, on_date);

-- Uma linha por pessoa da lista daquele dia: guarda também quem faltou.
create table public.ark_attendance (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  ark_id uuid not null,
  meeting_id uuid not null,
  person_id uuid not null,
  present boolean not null,
  visitor boolean not null default false,                    -- era visitante naquele dia
  unique (meeting_id, person_id),
  foreign key (ark_id, meeting_id) references public.ark_meetings (ark_id, id) on delete cascade,
  foreign key (organization_id, person_id) references public.people (organization_id, id) on delete cascade
);
create index ark_attendance_person_idx on public.ark_attendance (person_id);

-- ---------------------------------------------------------------- auditoria
-- O recado do encontro pode trazer pedidos de oração: não vai para o histórico.
create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    else p_row
  end
$$;
create trigger audit_ark_meetings after insert or update or delete on public.ark_meetings for each row execute function app.audit();

drop policy audit_log_select on public.audit_log;
create policy audit_log_select on public.audit_log for select to authenticated
  using (
    app.is_admin(organization_id)
    or (app.can(organization_id, app.roles_sensitive_read())
        and table_name not in ('people', 'sectors', 'arks', 'sector_people', 'ark_people', 'access_grants', 'duty_roles', 'rosters', 'roster_people', 'ark_meetings'))
  );

-- ---------------------------------------------------------------- RLS: só quem cuida da arca
alter table public.ark_meetings enable row level security;
alter table public.ark_attendance enable row level security;
create policy ark_meetings_select on public.ark_meetings for select to authenticated using (app.leads_ark(ark_id));
create policy ark_meetings_delete on public.ark_meetings for delete to authenticated using (app.leads_ark(ark_id));
create policy ark_attendance_select on public.ark_attendance for select to authenticated using (app.leads_ark(ark_id));

-- ---------------------------------------------------------------- funções da API
-- Grava o encontro inteiro de uma vez. p_visitors: [{"name": "...", "phone": "..."}], cadastrados como visitantes da arca.
create function public.save_ark_meeting(
  p_ark uuid, p_id uuid, p_date date, p_topic text, p_notes text, p_extra integer,
  p_present uuid[], p_visitors jsonb default '[]', p_consent boolean default false
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_org uuid; v_id uuid := p_id; v_person uuid; v jsonb;
  v_present uuid[] := coalesce(p_present, '{}');
begin
  if not app.leads_ark(p_ark) then raise exception 'Você não cuida desta arca.' using errcode = '42501'; end if;
  select organization_id into v_org from public.arks where id = p_ark;
  if p_date is null then raise exception 'Escolha a data do encontro.'; end if;
  if p_date > app.org_today(v_org) then raise exception 'Este dia ainda não chegou. Registre o encontro depois que ele acontecer.'; end if;
  if exists (select 1 from public.ark_meetings where ark_id = p_ark and on_date = p_date and id is distinct from p_id) then
    raise exception 'Esta arca já tem um encontro registrado neste dia. Abra-o na lista para alterar.';
  end if;
  if jsonb_typeof(coalesce(p_visitors, '[]')) <> 'array' or jsonb_array_length(coalesce(p_visitors, '[]')) > 20 then
    raise exception 'Cadastre até 20 visitantes por vez.';
  end if;

  if v_id is null then
    insert into public.ark_meetings (organization_id, ark_id, on_date, topic, notes, extra_visitors, created_by)
    values (v_org, p_ark, p_date, nullif(trim(p_topic), ''), nullif(trim(p_notes), ''), coalesce(p_extra, 0), auth.uid()) returning id into v_id;
    insert into public.ark_attendance (organization_id, ark_id, meeting_id, person_id, present, visitor)
    select v_org, p_ark, v_id, p.id, p.id = any(v_present), p.kind = 'visitante'
    from public.ark_people ap join public.people p on p.id = ap.person_id
    where ap.ark_id = p_ark and p.is_active;
  else
    update public.ark_meetings set on_date = p_date, topic = nullif(trim(p_topic), ''), notes = nullif(trim(p_notes), ''), extra_visitors = coalesce(p_extra, 0)
    where id = v_id and ark_id = p_ark;
    if not found then raise exception 'Encontro não encontrado.'; end if;
    update public.ark_attendance set present = person_id = any(v_present) where meeting_id = v_id;
    -- Quem entrou na arca depois só aparece no encontro antigo se esteve presente.
    insert into public.ark_attendance (organization_id, ark_id, meeting_id, person_id, present, visitor)
    select v_org, p_ark, v_id, p.id, true, p.kind = 'visitante'
    from public.ark_people ap join public.people p on p.id = ap.person_id
    where ap.ark_id = p_ark and p.id = any(v_present)
    on conflict (meeting_id, person_id) do nothing;
  end if;

  for v in select * from jsonb_array_elements(coalesce(p_visitors, '[]')) loop
    v_person := public.save_person(v_org, null, v ->> 'name', v ->> 'phone', null, null, 'visitante', null, null, p_consent, true, null, p_ark);
    insert into public.ark_attendance (organization_id, ark_id, meeting_id, person_id, present, visitor)
    values (v_org, p_ark, v_id, v_person, true, true);
  end loop;
  return v_id;
end $$;

-- Resumo dos encontros das arcas de quem está logado.
create function public.ark_meeting_summary(p_org uuid, p_since date, p_ark uuid default null)
returns table (id uuid, ark_id uuid, on_date date, topic text, present integer, visitors integer, listed integer)
language sql stable security definer set search_path = '' as $$
  select m.id, m.ark_id, m.on_date, m.topic,
    (count(a.id) filter (where a.present))::integer + m.extra_visitors,
    (count(a.id) filter (where a.present and a.visitor))::integer + m.extra_visitors,
    count(a.id)::integer
  from public.ark_meetings m left join public.ark_attendance a on a.meeting_id = m.id
  where m.organization_id = p_org and m.on_date >= p_since and (p_ark is null or m.ark_id = p_ark)
    and m.ark_id in (select k.id from public.arks k where k.organization_id = p_org and app.leads_ark(k.id))
  group by m.id
  order by m.on_date desc
$$;

-- ---------------------------------------------------------------- permissões
revoke all on public.ark_meetings, public.ark_attendance from anon, authenticated;
grant select, delete on public.ark_meetings to authenticated;
grant select on public.ark_attendance to authenticated;
revoke execute on function
  public.save_ark_meeting(uuid, uuid, date, text, text, integer, uuid[], jsonb, boolean),
  public.ark_meeting_summary(uuid, date, uuid) from public, anon;
grant execute on function
  public.save_ark_meeting(uuid, uuid, date, text, text, integer, uuid[], jsonb, boolean),
  public.ark_meeting_summary(uuid, date, uuid) to authenticated;
