-- SOLO LECTURA. Ejecutar antes de considerar migration_v0.9.4.2_directed_service_requests.sql.
with checks(check_name,expected,observed,matches,blocker) as (
  select 'profiles','present',coalesce(to_regclass('public.profiles')::text,'missing'),to_regclass('public.profiles') is not null,true union all
  select 'private_contacts','present',coalesce(to_regclass('public.private_contacts')::text,'missing'),to_regclass('public.private_contacts') is not null,true union all
  select 'jobs','present',coalesce(to_regclass('public.jobs')::text,'missing'),to_regclass('public.jobs') is not null,true union all
  select 'interests','present',coalesce(to_regclass('public.interests')::text,'missing'),to_regclass('public.interests') is not null,true union all
  select 'account_experiences','present',coalesce(to_regclass('public.account_experiences')::text,'missing'),to_regclass('public.account_experiences') is not null,true union all
  select 'arauka_experience','present',coalesce(to_regtype('public.arauka_experience')::text,'missing'),to_regtype('public.arauka_experience') is not null,true union all
  select 'arauka_profile_kind','present',coalesce(to_regtype('public.arauka_profile_kind')::text,'missing'),to_regtype('public.arauka_profile_kind') is not null,true union all
  select 'auth.uid()','present',coalesce(to_regprocedure('auth.uid()')::text,'missing'),to_regprocedure('auth.uid()') is not null,true union all
  select 'gen_random_uuid()','present',coalesce(to_regprocedure('gen_random_uuid()')::text,'missing'),to_regprocedure('gen_random_uuid()') is not null,true union all
  select 'get_shared_contact(uuid)','present',coalesce(to_regprocedure('public.get_shared_contact(uuid)')::text,'missing'),to_regprocedure('public.get_shared_contact(uuid)') is not null,true union all
  select 'instalador confiable','superuser o BYPASSRLS',coalesce((r.rolsuper or r.rolbypassrls)::text,'rol ausente'),coalesce(r.rolsuper or r.rolbypassrls,false),true
    from (select current_user role_name) installer_role left join pg_roles r on r.rolname=installer_role.role_name union all
  select 'tabla candidata','absent',coalesce(to_regclass('public.direct_service_requests')::text,'absent'),to_regclass('public.direct_service_requests') is null,true union all
  select 'tipo candidato','absent',coalesce(to_regtype('public.arauka_direct_request_status')::text,'absent'),to_regtype('public.arauka_direct_request_status') is null,true union all
  select 'funciones candidatas','0',count(*)::text,count(*)=0,true from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in ('create_direct_service_request','respond_to_direct_service_request','confirm_direct_service_agreement','cancel_direct_service_request','set_direct_request_contact_consent','get_direct_request_shared_contact') union all
  select 'experiencias proveedor invalidas','0',count(*)::text,count(*)=0,true from public.account_experiences
    where (experience='maestro' and profile_kind not in ('professional','business')) or (experience='empresa' and profile_kind<>'company') union all
  select 'trabajos actuales','informativo',count(*)::text,true,false from public.jobs union all
  select 'intereses actuales','informativo',count(*)::text,true,false from public.interests union all
  select 'contactos privados actuales','informativo',count(*)::text,true,false from public.private_contacts
), result as (
  select * from checks union all
  select 'RESUMEN',count(*)||' comprobaciones',count(*) filter(where matches)||' coincidencias; '||count(*) filter(where not matches)||' diferencias',
    bool_and(matches or not blocker),true from checks
)
select * from result order by case when check_name='RESUMEN' then 1 else 0 end,check_name;

-- Contrato estructural exacto usado por las RPC. Cualquier fila con matches=false bloquea.
with expected(table_schema,table_name,column_name,data_type) as (values
  ('public','profiles','id','uuid'),
  ('public','profiles','display_name','text'),
  ('public','profiles','company_name','text'),
  ('public','private_contacts','user_id','uuid'),
  ('public','private_contacts','phone','text'),
  ('public','account_experiences','user_id','uuid'),
  ('public','account_experiences','experience','USER-DEFINED'),
  ('public','account_experiences','profile_kind','USER-DEFINED'),
  ('auth','users','id','uuid')
)
select e.table_schema,e.table_name,e.column_name,e.data_type expected_type,
       coalesce(c.data_type,'missing') observed_type,
       c.column_name is not null and c.data_type=e.data_type as matches
from expected e left join information_schema.columns c
  on c.table_schema=e.table_schema and c.table_name=e.table_name and c.column_name=e.column_name
order by e.table_schema,e.table_name,e.column_name;

select count(*)=1 as private_contacts_user_id_unique_ok
from pg_constraint c join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
where n.nspname='public' and t.relname='private_contacts' and c.contype in ('p','u')
  and pg_get_constraintdef(c.oid) like '%(user_id)%';

with expected(type_name,enum_label) as (values
  ('arauka_experience','cliente'),('arauka_experience','maestro'),('arauka_experience','empresa'),
  ('arauka_profile_kind','professional'),('arauka_profile_kind','business'),('arauka_profile_kind','company')
)
select e.type_name,e.enum_label,count(pe.enumlabel)=1 as matches
from expected e cross join (select oid from pg_namespace where nspname='public') pn
left join pg_type pt on pt.typname=e.type_name and pt.typnamespace=pn.oid
left join pg_enum pe on pe.enumtypid=pt.oid and pe.enumlabel=e.enum_label
group by e.type_name,e.enum_label order by e.type_name,e.enum_label;

-- Confirmar que el flujo abierto conserva sus objetos antes de instalar.
select p.oid::regprocedure as function_signature,t.tgname,t.tgrelid::regclass as trigger_table
from pg_trigger t join pg_proc p on p.oid=t.tgfoid join pg_namespace n on n.oid=p.pronamespace
where not t.tgisinternal and n.nspname='public'
  and ((t.tgname='trigger_job_update' and t.tgrelid='public.jobs'::regclass)
    or (t.tgname='trigger_interest_update' and t.tgrelid='public.interests'::regclass))
order by t.tgname;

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

-- Huella del contenido, no solo de los nombres. Exportar y comparar exactamente
-- con la misma consulta del postflight; cualquier diferencia bloquea.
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
