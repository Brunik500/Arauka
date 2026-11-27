-- ARAUKA v0.9.4.2 - solicitudes privadas dirigidas y acuerdo bilateral.
-- CANDIDATA LOCAL: no autorizada para Staging ni Produccion.
-- Requiere schema.sql y v0.9-v0.9.4. No modifica jobs, interests ni sus RPC.

begin;

do $$
declare v_missing text;
declare v_runner_can_bypass boolean;
begin
  select required.name into v_missing
  from (values ('profiles'),('private_contacts'),('jobs'),('interests'),('account_experiences')) required(name)
  where to_regclass('public.'||required.name) is null limit 1;
  if v_missing is not null then raise exception 'Falta public.% requerida por v0.9.4.2',v_missing; end if;
  if to_regtype('public.arauka_experience') is null then raise exception 'Falta public.arauka_experience de v0.9'; end if;
  if to_regtype('public.arauka_profile_kind') is null then raise exception 'Falta public.arauka_profile_kind de v0.9'; end if;
  if (select count(*) from pg_enum e where e.enumtypid='public.arauka_experience'::regtype
      and e.enumlabel in ('cliente','maestro','empresa'))<>3 then
    raise exception 'public.arauka_experience no contiene cliente, maestro y empresa';
  end if;
  if (select count(*) from pg_enum e where e.enumtypid='public.arauka_profile_kind'::regtype
      and e.enumlabel in ('professional','business','company'))<>3 then
    raise exception 'public.arauka_profile_kind no contiene professional, business y company';
  end if;
  select required.object_name into v_missing
  from (values
    ('public.profiles.id'),('public.profiles.display_name'),('public.profiles.company_name'),
    ('public.private_contacts.user_id'),('public.private_contacts.phone'),
    ('public.account_experiences.user_id'),('public.account_experiences.experience'),
    ('public.account_experiences.profile_kind'),('auth.users.id')
  ) required(object_name)
  where not exists (
    select 1
    from information_schema.columns c
    where c.table_schema=split_part(required.object_name,'.',1)
      and c.table_name=split_part(required.object_name,'.',2)
      and c.column_name=split_part(required.object_name,'.',3)
  ) limit 1;
  if v_missing is not null then raise exception 'Falta columna requerida por v0.9.4.2: %',v_missing; end if;
  if to_regprocedure('auth.uid()') is null then raise exception 'Falta auth.uid()'; end if;
  if to_regprocedure('public.get_shared_contact(uuid)') is null then raise exception 'Falta RPC heredada public.get_shared_contact(uuid)'; end if;
  if to_regprocedure('gen_random_uuid()') is null then raise exception 'Falta gen_random_uuid() de pgcrypto'; end if;
  if not exists (
    select 1 from pg_constraint c
    join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
    where n.nspname='public' and t.relname='private_contacts' and c.contype in ('p','u')
      and pg_get_constraintdef(c.oid) like '%(user_id)%'
  ) then raise exception 'private_contacts.user_id debe ser unico para evitar contactos duplicados'; end if;
  if current_user in ('anon','authenticated','service_role') then raise exception 'Rol de instalacion no confiable: %',current_user; end if;
  select rolsuper or rolbypassrls into v_runner_can_bypass from pg_roles where rolname=current_user;
  if not coalesce(v_runner_can_bypass,false) then raise exception 'El rol de instalacion debe poder omitir RLS'; end if;
  if to_regclass('public.direct_service_requests') is not null
     or to_regtype('public.arauka_direct_request_status') is not null
     or exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
       where n.nspname='public' and p.proname in (
         'create_direct_service_request','respond_to_direct_service_request',
         'confirm_direct_service_agreement','cancel_direct_service_request',
         'set_direct_request_contact_consent','get_direct_request_shared_contact')) then
    raise exception 'v0.9.4.2 ya esta instalada o existen objetos parciales; ejecutar auditoria antes de continuar';
  end if;
end $$;

create type public.arauka_direct_request_status as enum (
  'pending_response',
  'provider_accepted',
  'rejected',
  'agreement_confirmed',
  'cancelled'
);

create table public.direct_service_requests (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.profiles(id) on delete cascade,
  provider_id uuid not null references public.profiles(id) on delete cascade,
  idempotency_key uuid not null,
  request_type text not null check(char_length(btrim(request_type)) between 2 and 70),
  description text not null check(char_length(btrim(description)) between 20 and 4000),
  category text not null check(char_length(btrim(category)) between 1 and 70),
  locality text not null check(char_length(btrim(locality)) between 1 and 70),
  status public.arauka_direct_request_status not null default 'pending_response',
  provider_responded_at timestamptz,
  provider_accepted_at timestamptz,
  provider_rejected_at timestamptz,
  client_confirmed_at timestamptz,
  agreement_confirmed_at timestamptz,
  client_contact_consented_at timestamptz,
  provider_contact_consented_at timestamptz,
  cancelled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint direct_request_distinct_participants check(client_id<>provider_id),
  constraint direct_request_idempotency unique(client_id,idempotency_key),
  constraint direct_request_state_consistency check(
    (status='pending_response' and provider_responded_at is null and provider_accepted_at is null
      and provider_rejected_at is null and client_confirmed_at is null and agreement_confirmed_at is null
      and client_contact_consented_at is null and provider_contact_consented_at is null and cancelled_at is null)
    or
    (status='provider_accepted' and provider_responded_at is not null and provider_accepted_at is not null
      and provider_rejected_at is null and client_confirmed_at is null and agreement_confirmed_at is null
      and client_contact_consented_at is null and provider_contact_consented_at is null and cancelled_at is null)
    or
    (status='rejected' and provider_responded_at is not null and provider_accepted_at is null
      and provider_rejected_at is not null and client_confirmed_at is null and agreement_confirmed_at is null
      and client_contact_consented_at is null and provider_contact_consented_at is null and cancelled_at is null)
    or
    (status='agreement_confirmed' and provider_responded_at is not null and provider_accepted_at is not null
      and provider_rejected_at is null and client_confirmed_at is not null and agreement_confirmed_at is not null
      and cancelled_at is null)
    or
    (status='cancelled' and cancelled_at is not null and provider_rejected_at is null
      and client_confirmed_at is null and agreement_confirmed_at is null
      and client_contact_consented_at is null and provider_contact_consented_at is null
      and ((provider_responded_at is null and provider_accepted_at is null)
        or (provider_responded_at is not null and provider_accepted_at is not null)))
  )
);

create index direct_requests_client_idx on public.direct_service_requests(client_id,created_at desc);
create index direct_requests_provider_idx on public.direct_service_requests(provider_id,status,created_at desc);

alter table public.direct_service_requests enable row level security;
create policy "direct requests participants read" on public.direct_service_requests
for select to authenticated using(auth.uid()=client_id or auth.uid()=provider_id);

revoke all on table public.direct_service_requests from public,anon,authenticated,service_role;
grant select on table public.direct_service_requests to authenticated;
revoke usage on type public.arauka_direct_request_status from public,anon,service_role;
grant usage on type public.arauka_direct_request_status to authenticated;

create function public.create_direct_service_request(
  p_provider_id uuid,
  p_request_type text,
  p_description text,
  p_category text,
  p_locality text,
  p_idempotency_key uuid
) returns uuid
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
set row_security=off
as $$
declare v_actor uuid:=auth.uid();
declare v_id uuid;
declare v_existing public.direct_service_requests%rowtype;
begin
  if v_actor is null then raise exception 'Autenticacion requerida'; end if;
  if p_provider_id is null or p_provider_id=v_actor then raise exception 'Prestador destinatario invalido'; end if;
  if p_idempotency_key is null then raise exception 'Clave de idempotencia requerida'; end if;
  if char_length(btrim(coalesce(p_request_type,''))) not between 2 and 70
     or char_length(btrim(coalesce(p_description,''))) not between 20 and 4000
     or char_length(btrim(coalesce(p_category,''))) not between 1 and 70
     or char_length(btrim(coalesce(p_locality,''))) not between 1 and 70 then
    raise exception 'Datos de solicitud invalidos';
  end if;
  if not exists(select 1 from public.account_experiences e
    where e.user_id=v_actor and e.experience in ('cliente','empresa')) then
    raise exception 'La cuenta no tiene capacidad de contratacion';
  end if;
  if not exists(select 1 from public.account_experiences e join auth.users u on u.id=e.user_id
    where e.user_id=p_provider_id and e.experience in ('maestro','empresa')) then
    raise exception 'El destinatario no es un prestador activo';
  end if;

  insert into public.direct_service_requests(
    client_id,provider_id,idempotency_key,request_type,description,category,locality
  ) values (
    v_actor,p_provider_id,p_idempotency_key,btrim(p_request_type),btrim(p_description),btrim(p_category),btrim(p_locality)
  ) on conflict(client_id,idempotency_key) do nothing returning id into v_id;

  if v_id is not null then return v_id; end if;
  select * into v_existing from public.direct_service_requests
  where client_id=v_actor and idempotency_key=p_idempotency_key;
  if not found then raise exception 'No fue posible resolver la solicitud idempotente'; end if;
  if v_existing.provider_id is distinct from p_provider_id
     or v_existing.request_type is distinct from btrim(p_request_type)
     or v_existing.description is distinct from btrim(p_description)
     or v_existing.category is distinct from btrim(p_category)
     or v_existing.locality is distinct from btrim(p_locality) then
    raise exception 'La clave de idempotencia ya fue usada con otros datos';
  end if;
  return v_existing.id;
end $$;

create function public.respond_to_direct_service_request(p_request_id uuid,p_decision text)
returns public.arauka_direct_request_status
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
set row_security=off
as $$
declare v_actor uuid:=auth.uid();
declare v_request public.direct_service_requests%rowtype;
declare v_now timestamptz:=clock_timestamp();
begin
  if v_actor is null then raise exception 'Autenticacion requerida'; end if;
  if p_decision is null or p_decision not in ('accept','reject') then raise exception 'Decision invalida'; end if;
  select * into v_request from public.direct_service_requests where id=p_request_id for update;
  if not found or v_request.provider_id<>v_actor then raise exception 'Solicitud no disponible para este prestador'; end if;
  if v_request.status<>'pending_response' then raise exception 'La solicitud ya fue respondida'; end if;
  if p_decision='accept' then
    update public.direct_service_requests set status='provider_accepted',provider_responded_at=v_now,
      provider_accepted_at=v_now,updated_at=v_now where id=p_request_id;
    return 'provider_accepted';
  end if;
  update public.direct_service_requests set status='rejected',provider_responded_at=v_now,
    provider_rejected_at=v_now,updated_at=v_now where id=p_request_id;
  return 'rejected';
end $$;

create function public.confirm_direct_service_agreement(p_request_id uuid)
returns public.arauka_direct_request_status
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
set row_security=off
as $$
declare v_actor uuid:=auth.uid();
declare v_request public.direct_service_requests%rowtype;
declare v_now timestamptz:=clock_timestamp();
begin
  if v_actor is null then raise exception 'Autenticacion requerida'; end if;
  select * into v_request from public.direct_service_requests where id=p_request_id for update;
  if not found or v_request.client_id<>v_actor then raise exception 'Solicitud no disponible para este cliente'; end if;
  if v_request.status<>'provider_accepted' then raise exception 'La solicitud no espera confirmacion del cliente'; end if;
  update public.direct_service_requests set status='agreement_confirmed',client_confirmed_at=v_now,
    agreement_confirmed_at=v_now,updated_at=v_now where id=p_request_id;
  return 'agreement_confirmed';
end $$;

create function public.cancel_direct_service_request(p_request_id uuid)
returns public.arauka_direct_request_status
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
set row_security=off
as $$
declare v_actor uuid:=auth.uid();
declare v_request public.direct_service_requests%rowtype;
declare v_now timestamptz:=clock_timestamp();
begin
  if v_actor is null then raise exception 'Autenticacion requerida'; end if;
  select * into v_request from public.direct_service_requests where id=p_request_id for update;
  if not found or v_actor not in (v_request.client_id,v_request.provider_id) then raise exception 'Solicitud no disponible'; end if;
  if not ((v_actor=v_request.client_id and v_request.status in ('pending_response','provider_accepted'))
       or (v_actor=v_request.provider_id and v_request.status='provider_accepted')) then
    raise exception 'La solicitud no se puede cancelar en su estado actual';
  end if;
  update public.direct_service_requests set status='cancelled',cancelled_at=v_now,updated_at=v_now where id=p_request_id;
  return 'cancelled';
end $$;

create function public.set_direct_request_contact_consent(p_request_id uuid,p_consent boolean)
returns void
language plpgsql security definer
set search_path=pg_catalog,public,pg_temp
set row_security=off
as $$
declare v_actor uuid:=auth.uid();
declare v_request public.direct_service_requests%rowtype;
declare v_now timestamptz:=clock_timestamp();
begin
  if v_actor is null then raise exception 'Autenticacion requerida'; end if;
  select * into v_request from public.direct_service_requests where id=p_request_id for update;
  if not found or v_actor not in (v_request.client_id,v_request.provider_id) then raise exception 'Solicitud no disponible'; end if;
  if v_request.status<>'agreement_confirmed' then raise exception 'El acuerdo aun no esta confirmado'; end if;
  if v_actor=v_request.client_id then
    update public.direct_service_requests set client_contact_consented_at=case when p_consent then v_now else null end,
      updated_at=v_now where id=p_request_id;
  else
    update public.direct_service_requests set provider_contact_consented_at=case when p_consent then v_now else null end,
      updated_at=v_now where id=p_request_id;
  end if;
end $$;

create function public.get_direct_request_shared_contact(p_request_id uuid)
returns table(display_name text,phone text)
language sql stable security definer
set search_path=pg_catalog,public,pg_temp
set row_security=off
as $$
  select case when auth.uid()=r.client_id
      then coalesce(nullif(pp.company_name,''),pp.display_name)
      else cp.display_name end,
    case when auth.uid()=r.client_id then ppc.phone else cpc.phone end
  from public.direct_service_requests r
  join public.profiles pp on pp.id=r.provider_id
  join public.profiles cp on cp.id=r.client_id
  left join public.private_contacts ppc on ppc.user_id=r.provider_id
  left join public.private_contacts cpc on cpc.user_id=r.client_id
  where r.id=p_request_id and r.status='agreement_confirmed'
    and r.client_contact_consented_at is not null and r.provider_contact_consented_at is not null
    and auth.uid() in (r.client_id,r.provider_id) and auth.uid() is not null;
$$;

alter function public.create_direct_service_request(uuid,text,text,text,text,uuid) owner to current_user;
alter function public.respond_to_direct_service_request(uuid,text) owner to current_user;
alter function public.confirm_direct_service_agreement(uuid) owner to current_user;
alter function public.cancel_direct_service_request(uuid) owner to current_user;
alter function public.set_direct_request_contact_consent(uuid,boolean) owner to current_user;
alter function public.get_direct_request_shared_contact(uuid) owner to current_user;

revoke all on function public.create_direct_service_request(uuid,text,text,text,text,uuid) from public,anon,authenticated,service_role;
revoke all on function public.respond_to_direct_service_request(uuid,text) from public,anon,authenticated,service_role;
revoke all on function public.confirm_direct_service_agreement(uuid) from public,anon,authenticated,service_role;
revoke all on function public.cancel_direct_service_request(uuid) from public,anon,authenticated,service_role;
revoke all on function public.set_direct_request_contact_consent(uuid,boolean) from public,anon,authenticated,service_role;
revoke all on function public.get_direct_request_shared_contact(uuid) from public,anon,authenticated,service_role;
grant execute on function public.create_direct_service_request(uuid,text,text,text,text,uuid) to authenticated;
grant execute on function public.respond_to_direct_service_request(uuid,text) to authenticated;
grant execute on function public.confirm_direct_service_agreement(uuid) to authenticated;
grant execute on function public.cancel_direct_service_request(uuid) to authenticated;
grant execute on function public.set_direct_request_contact_consent(uuid,boolean) to authenticated;
grant execute on function public.get_direct_request_shared_contact(uuid) to authenticated;

comment on table public.direct_service_requests is 'Solicitudes privadas dirigidas; solo participantes pueden leerlas y toda escritura usa RPC.';
notify pgrst,'reload schema';
commit;
