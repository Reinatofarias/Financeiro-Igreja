-- Eventos: cada pessoa tem a própria inscrição, com nome, telefone, cidade e documento, e o próprio ingresso.
-- Quem inscreve a família faz tudo de uma vez: as inscrições ficam ligadas por group_id, que também é o link com todos os ingressos.

alter table public.event_registrations
  add column group_id uuid not null default gen_random_uuid(),
  add column city text check (length(city) between 2 and 80),
  add column document_type text check (document_type in ('cpf', 'rg')),
  add column document text check (document ~ '^[0-9A-Z]{4,15}$'),
  add column email text check (length(email) <= 254 and email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  add column emailed_at timestamptz,
  add constraint event_registrations_document check ((document is null) = (document_type is null));
create index event_registrations_group_idx on public.event_registrations (group_id);
-- O documento diz quem é a pessoa. Na mesma casa, o telefone e o primeiro nome podem repetir.
drop index public.event_registrations_same_person;
create unique index event_registrations_document_unique on public.event_registrations (event_id, document_type, document);

-- Documento e e-mail não saem na leitura da tabela: só por event_people, conforme quem pede.
revoke select on public.event_registrations from authenticated;
grant select (id, organization_id, event_id, group_id, token, full_name, phone, people, first_visit, created_at, checked_in_at, checked_in_by, emailed_at)
  on public.event_registrations to authenticated;

create function app.valid_cpf(p text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare s integer; d integer;
begin
  if p !~ '^\d{11}$' or p ~ '^(\d)\1{10}$' then return false; end if;
  for n in 9..10 loop
    s := 0;
    for i in 1..n loop s := s + substr(p, i, 1)::integer * (n + 2 - i); end loop;
    d := (s * 10) % 11 % 10;
    if d <> substr(p, n + 1, 1)::integer then return false; end if;
  end loop;
  return true;
end $$;

-- Quem recebe na porta vê só o fim do documento, para conferir. O número inteiro é de quem organiza.
create function public.event_people(p_event uuid) returns table (id uuid, city text, document_type text, document text, email text)
language sql stable security definer set search_path = '' as $$
  select r.id, r.city, r.document_type,
    case when app.oversees(e.organization_id) then r.document else '•••' || right(r.document, 3) end,
    case when app.oversees(e.organization_id) then r.email end
  from public.event_registrations r join public.events e on e.id = r.event_id
  where e.id = p_event and app.serves_event(e.organization_id, e.sector_id)
$$;

-- ---------------------------------------------------------------- inscrição pelo site
-- p_people: lista de {name, phone, city, document_type, document, first}. Devolve o link com todos os ingressos.
create function public.register_people(p_slug text, p_people jsonb, p_email text, p_consent boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  e public.events; v_group uuid := gen_random_uuid(); v_count integer; v_taken integer; x jsonb; n integer := 0; v_who text;
  v_name text; v_phone text; v_city text; v_type text; v_doc text;
  v_email text := lower(nullif(trim(coalesce(p_email, '')), ''));
begin
  if jsonb_typeof(p_people) is distinct from 'array' then raise exception 'Informe quem vai participar.'; end if;
  v_count := jsonb_array_length(p_people);
  if v_count not between 1 and 10 then raise exception 'Inscreva até 10 pessoas por vez.'; end if;
  if not coalesce(p_consent, false) then raise exception 'Marque a autorização para se inscrever.'; end if;
  if v_email is null or length(v_email) > 254 or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'Confira o e-mail que vai receber os ingressos.'; end if;
  -- Trava o evento: duas inscrições ao mesmo tempo não passam do número de vagas.
  select * into e from public.events where slug = p_slug and status = 'publicado'
    and organization_id = (select id from public.organizations order by created_at limit 1) for update;
  if e.id is null or not e.registration or app.event_over(e) then raise exception 'As inscrições deste evento estão encerradas.'; end if;
  if (select count(*) from public.event_registrations where event_id = e.id and created_at > now() - interval '1 hour') >= 400
    or (select count(distinct group_id) from public.event_registrations where organization_id = e.organization_id and email = v_email and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'Recebemos muitas inscrições agora. Tente de novo daqui a pouco.';
  end if;
  if e.capacity is not null then
    select coalesce(sum(people), 0) into v_taken from public.event_registrations where event_id = e.id;
    if v_taken >= e.capacity then raise exception 'As vagas acabaram.'; end if;
    if v_taken + v_count > e.capacity then
      raise exception '%', case when e.capacity - v_taken = 1 then 'Resta só 1 vaga.' else format('Restam só %s vagas.', e.capacity - v_taken) end;
    end if;
  end if;
  for x in select value from jsonb_array_elements(p_people) loop
    n := n + 1;
    v_who := case when v_count > 1 then format('Pessoa %s: ', n) else '' end;
    v_name := regexp_replace(trim(coalesce(x ->> 'name', '')), '\s+', ' ', 'g');
    v_phone := regexp_replace(coalesce(x ->> 'phone', ''), '\D', '', 'g');
    v_city := regexp_replace(trim(coalesce(x ->> 'city', '')), '\s+', ' ', 'g');
    v_type := x ->> 'document_type';
    v_doc := regexp_replace(upper(coalesce(x ->> 'document', '')), '[^0-9A-Z]', '', 'g');
    if length(v_name) not between 5 and 120 or v_name !~ '\S \S' then raise exception '%escreva o nome e o sobrenome.', v_who; end if;
    if v_phone !~ '^\d{10,13}$' then raise exception '%confira o telefone, com o DDD.', v_who; end if;
    if length(v_city) not between 2 and 80 then raise exception '%escreva a cidade.', v_who; end if;
    if v_type is null or v_type not in ('cpf', 'rg') then raise exception '%escolha CPF ou RG.', v_who; end if;
    if v_type = 'cpf' and not app.valid_cpf(v_doc) then raise exception '%confira o número do CPF.', v_who; end if;
    if v_type = 'rg' and v_doc !~ '^[0-9A-Z]{4,15}$' then raise exception '%confira o número do RG.', v_who; end if;
    if exists (select 1 from public.event_registrations where event_id = e.id and document_type = v_type and document = v_doc) then
      raise exception '%este documento já está inscrito neste evento.', v_who;
    end if;
    insert into public.event_registrations (organization_id, event_id, group_id, full_name, phone, city, document_type, document, email, first_visit)
    values (e.organization_id, e.id, v_group, v_name, v_phone, v_city, v_type, v_doc, v_email, coalesce((x ->> 'first')::boolean, false));
  end loop;
  return v_group;
end $$;

-- O link do grupo mostra todos os ingressos; o de uma pessoa, só o dela.
create function public.event_tickets(p_token uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'event', (select app.public_event(e) from public.events e where e.id = (array_agg(r.event_id))[1]),
    'emailed', bool_and(r.emailed_at is not null),
    'tickets', jsonb_agg(jsonb_build_object('id', r.id, 'token', r.token, 'name', r.full_name, 'people', r.people, 'arrived', r.checked_in_at is not null) order by r.created_at, r.full_name))
  from public.event_registrations r where r.group_id = p_token or r.token = p_token
  having count(*) > 0
$$;

create function public.tickets_email(p_group uuid) returns text
language sql stable security definer set search_path = '' as $$
  select email from public.event_registrations where group_id = p_group and email is not null limit 1
$$;
create function public.mark_tickets_emailed(p_group uuid) returns void
language sql security definer set search_path = '' as $$
  update public.event_registrations set emailed_at = now() where group_id = p_group
$$;

-- ---------------------------------------------------------------- apagar
-- Apaga o evento e, junto, as inscrições. A tela avisa quantas são antes.
create or replace function public.delete_event(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid;
begin
  select organization_id into v_org from public.events where id = p_id for update;
  if v_org is null or not app.oversees(v_org) then
    raise exception 'Só administradores e pastores organizam os eventos.' using errcode = '42501';
  end if;
  delete from public.events where id = p_id;
end $$;

create or replace function app.redact(p_table text, p_row jsonb) returns jsonb
language sql immutable as $$
  select case
    when p_row is null then null
    when p_table in ('donors', 'contacts') then p_row - 'document' - 'pix_key' - 'phone' - 'email'
    when p_table = 'people' then p_row - 'full_name' - 'phone' - 'email' - 'birth_date' - 'guardian_name' - 'guardian_phone'
    when p_table = 'roster_people' then p_row - 'token' - 'note'
    when p_table = 'ark_meetings' then p_row - 'notes'
    when p_table = 'prayer_requests' then p_row - 'request' - 'person_id'
    when p_table = 'visitor_journeys' then p_row - 'prayer' - 'neighborhood' - 'how_found' - 'person_id'
    when p_table = 'sector_referrals' then p_row - 'note' - 'person_id'
    when p_table = 'event_registrations' then p_row - 'token' - 'group_id' - 'full_name' - 'phone' - 'email' - 'city' - 'document' - 'document_type'
    when p_table = 'kids' then p_row - 'full_name' - 'birth_date' - 'care' - 'guardian_name' - 'guardian_phone' - 'pickup'
    when p_table = 'kid_checkins' then p_row - 'code' - 'out_note'
    when p_table = 'students' then p_row - 'token' - 'full_name' - 'phone'
    else p_row
  end
$$;

revoke execute on function app.valid_cpf(text), public.event_people(uuid), public.register_people(text, jsonb, text, boolean), public.event_tickets(uuid),
  public.tickets_email(uuid), public.mark_tickets_emailed(uuid) from public, anon, authenticated;
grant execute on function public.event_people(uuid) to authenticated;
grant execute on function public.register_people(text, jsonb, text, boolean), public.event_tickets(uuid), public.tickets_email(uuid), public.mark_tickets_emailed(uuid) to service_role;
