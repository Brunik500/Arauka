-- ROLLBACK ESTRUCTURAL. NO ES SOLO LECTURA.
-- Solo admite retirar la candidata si nunca se creo una solicitud real.
begin;
do $$
declare v_has_rows boolean;
begin
  if to_regclass('public.direct_service_requests') is not null then
    execute 'select exists(select 1 from public.direct_service_requests)' into v_has_rows;
  end if;
  if coalesce(v_has_rows,false) then
    raise exception 'Rollback bloqueado: existen solicitudes dirigidas; conservar datos y preparar una migracion de reversa especifica';
  end if;
end $$;
drop function if exists public.get_direct_request_shared_contact(uuid);
drop function if exists public.set_direct_request_contact_consent(uuid,boolean);
drop function if exists public.cancel_direct_service_request(uuid);
drop function if exists public.confirm_direct_service_agreement(uuid);
drop function if exists public.respond_to_direct_service_request(uuid,text);
drop function if exists public.create_direct_service_request(uuid,text,text,text,text,uuid);
drop table if exists public.direct_service_requests;
drop type if exists public.arauka_direct_request_status;
notify pgrst,'reload schema';
commit;
