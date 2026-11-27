-- SOLO LECTURA. Ejecutar despues de instalar la candidata v0.9.4.2.
select to_regclass('public.direct_service_requests') direct_requests,
       to_regtype('public.arauka_direct_request_status') request_status_type;

select c.relrowsecurity as rls_enabled,
       not has_table_privilege('anon','public.direct_service_requests','SELECT') as anon_select_denied_ok,
       not has_table_privilege('service_role','public.direct_service_requests','SELECT') as service_select_denied_ok,
       has_table_privilege('authenticated','public.direct_service_requests','SELECT') as authenticated_select_ok,
       not (has_table_privilege('authenticated','public.direct_service_requests','INSERT') or
            has_table_privilege('authenticated','public.direct_service_requests','UPDATE') or
            has_table_privilege('authenticated','public.direct_service_requests','DELETE')) as authenticated_direct_write_denied_ok
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relname='direct_service_requests';

select policyname,cmd,roles,qual,with_check from pg_policies
where schemaname='public' and tablename='direct_service_requests'
order by cmd,policyname;

select count(*)=1 as only_participant_select_policy_ok,
       coalesce(bool_and(cmd='SELECT' and roles=array['authenticated']::name[]
         and qual='((auth.uid() = client_id) OR (auth.uid() = provider_id))'),false) as participant_predicate_ok
from pg_policies
where schemaname='public' and tablename='direct_service_requests';

with expected(name,args,result_type) as (values
  ('create_direct_service_request','uuid, text, text, text, text, uuid','uuid'),
  ('respond_to_direct_service_request','uuid, text','arauka_direct_request_status'),
  ('confirm_direct_service_agreement','uuid','arauka_direct_request_status'),
  ('cancel_direct_service_request','uuid','arauka_direct_request_status'),
  ('set_direct_request_contact_consent','uuid, boolean','void'),
  ('get_direct_request_shared_contact','uuid','TABLE(display_name text, phone text)')
), installed as (
  select p.oid,p.proname,oidvectortypes(p.proargtypes) args,p.prosecdef,p.proconfig,r.rolname owner_name,
         r.rolsuper or r.rolbypassrls owner_bypasses_rls,pg_get_function_result(p.oid) result_type
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace join pg_roles r on r.oid=p.proowner
  where n.nspname='public' and p.proname in (select name from expected)
)
select e.name,e.args expected_args,i.oid::regprocedure installed_signature,
       i.oid is not null as installed_ok,
       coalesce(i.result_type=e.result_type,false) as result_contract_ok,
       coalesce(i.prosecdef,false) as security_definer_ok,
       coalesce(i.proconfig @> array['search_path=pg_catalog, public, pg_temp','row_security=off'],false) as secure_config_ok,
       coalesce(i.owner_name not in ('anon','authenticated','service_role') and i.owner_bypasses_rls,false) as trusted_owner_ok,
       i.oid is not null and has_function_privilege('authenticated',i.oid,'EXECUTE') as authenticated_execute_ok,
       i.oid is not null and not has_function_privilege('anon',i.oid,'EXECUTE') as anon_execute_denied_ok,
       i.oid is not null and not has_function_privilege('service_role',i.oid,'EXECUTE') as service_execute_denied_ok
from expected e left join installed i on i.proname=e.name and i.args=e.args order by e.name;

with candidate_names(name) as (values
  ('create_direct_service_request'),('respond_to_direct_service_request'),
  ('confirm_direct_service_agreement'),('cancel_direct_service_request'),
  ('set_direct_request_contact_consent'),('get_direct_request_shared_contact')
)
select count(*)=6 as exactly_six_signatures_ok,
       count(*) filter(where exists(
         select 1 from aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) acl
         where acl.grantee=0 and acl.privilege_type='EXECUTE'
       ))=0 as public_execute_denied_ok
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in (select name from candidate_names);

select enumlabel,enumsortorder from pg_enum e join pg_type t on t.oid=e.enumtypid join pg_namespace n on n.oid=t.typnamespace
where n.nspname='public' and t.typname='arauka_direct_request_status' order by enumsortorder;

select has_type_privilege('authenticated','public.arauka_direct_request_status','USAGE') as authenticated_type_usage_ok,
       not has_type_privilege('anon','public.arauka_direct_request_status','USAGE') as anon_type_usage_denied_ok,
       not has_type_privilege('service_role','public.arauka_direct_request_status','USAGE') as service_type_usage_denied_ok;

select c.conname,pg_get_constraintdef(c.oid) definition
from pg_constraint c join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
where n.nspname='public' and t.relname='direct_service_requests' order by c.conname;

select array_agg(column_name order by ordinal_position) filter(where column_name in
         ('email','phone','rut','tax_address','representative','document','storage_path')) is null
       as no_private_contact_or_document_columns_ok
from information_schema.columns
where table_schema='public' and table_name='direct_service_requests';

select count(*) total_requests,
       count(*) filter(where client_id=provider_id) invalid_same_participant,
       count(*) filter(where status='agreement_confirmed' and agreement_confirmed_at is null) invalid_confirmed,
       count(*) filter(where status<>'agreement_confirmed' and
         (client_contact_consented_at is not null or provider_contact_consented_at is not null)) premature_contact_consents
from public.direct_service_requests;

-- El flujo abierto debe conservar tablas, triggers y policies.
select to_regclass('public.jobs') jobs,to_regclass('public.interests') interests,
       to_regprocedure('public.get_shared_contact(uuid)') legacy_contact_rpc;
select t.tgname,t.tgrelid::regclass trigger_table from pg_trigger t
where not t.tgisinternal and t.tgname in ('trigger_job_update','trigger_interest_update') order by t.tgname;
select p.oid::regprocedure object_signature,
       md5(pg_get_functiondef(p.oid)) definition_fingerprint
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.oid in (
  to_regprocedure('public.get_shared_contact(uuid)'),
  to_regprocedure('public.validate_job_update()'),
  to_regprocedure('public.validate_interest_update()')
)
order by p.oid::regprocedure::text;
select t.tgname,t.tgrelid::regclass trigger_table,
       md5(pg_get_triggerdef(t.oid,true)) trigger_definition_fingerprint
from pg_trigger t
where not t.tgisinternal and t.tgname in ('trigger_job_update','trigger_interest_update')
order by t.tgname;
select policyname,tablename,cmd,roles,qual,with_check from pg_policies
where schemaname='public' and tablename in ('jobs','interests') order by tablename,cmd,policyname;

-- Debe coincidir exactamente con las huellas exportadas por el preflight.
with legacy_policies as (
  select tablename,policyname,cmd,roles,qual,with_check,
         md5(concat_ws(chr(31),tablename,policyname,cmd,roles::text,
           coalesce(qual,'<null>'),coalesce(with_check,'<null>'))) policy_fingerprint
  from pg_policies
  where schemaname='public' and tablename in ('jobs','interests')
)
select tablename,policyname,cmd,roles,qual,with_check,policy_fingerprint
from legacy_policies order by tablename,cmd,policyname;

with legacy_policies as (
  select tablename,policyname,
         md5(concat_ws(chr(31),tablename,policyname,cmd,roles::text,
           coalesce(qual,'<null>'),coalesce(with_check,'<null>'))) policy_fingerprint
  from pg_policies
  where schemaname='public' and tablename in ('jobs','interests')
)
select count(*) policy_count,
       md5(string_agg(policy_fingerprint,',' order by tablename,policyname)) legacy_policy_set_fingerprint
from legacy_policies;
