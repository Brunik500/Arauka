-- SOLO LECTURA. Baseline consolidado previo a v0.9.4.2.
-- Una unica consulta exportable. Las filas baseline usan matches=NULL porque
-- todavia no existe un postflight contra el cual compararlas.
with
base_checks(check_name,expected,observed,matches,blocker,sort_order) as (
  select 'profiles','present',coalesce(to_regclass('public.profiles')::text,'missing'),to_regclass('public.profiles') is not null,true,10 union all
  select 'private_contacts','present',coalesce(to_regclass('public.private_contacts')::text,'missing'),to_regclass('public.private_contacts') is not null,true,10 union all
  select 'jobs','present',coalesce(to_regclass('public.jobs')::text,'missing'),to_regclass('public.jobs') is not null,true,10 union all
  select 'interests','present',coalesce(to_regclass('public.interests')::text,'missing'),to_regclass('public.interests') is not null,true,10 union all
  select 'account_experiences','present',coalesce(to_regclass('public.account_experiences')::text,'missing'),to_regclass('public.account_experiences') is not null,true,10 union all
  select 'arauka_experience','present',coalesce(to_regtype('public.arauka_experience')::text,'missing'),to_regtype('public.arauka_experience') is not null,true,10 union all
  select 'arauka_profile_kind','present',coalesce(to_regtype('public.arauka_profile_kind')::text,'missing'),to_regtype('public.arauka_profile_kind') is not null,true,10 union all
  select 'auth.uid()','present',coalesce(to_regprocedure('auth.uid()')::text,'missing'),to_regprocedure('auth.uid()') is not null,true,10 union all
  select 'gen_random_uuid()','present',coalesce(to_regprocedure('gen_random_uuid()')::text,'missing'),to_regprocedure('gen_random_uuid()') is not null,true,10 union all
  select 'get_shared_contact(uuid)','present',coalesce(to_regprocedure('public.get_shared_contact(uuid)')::text,'missing'),to_regprocedure('public.get_shared_contact(uuid)') is not null,true,10 union all
  select 'instalador confiable','superuser o BYPASSRLS',coalesce((r.rolsuper or r.rolbypassrls)::text,'rol ausente'),coalesce(r.rolsuper or r.rolbypassrls,false),true,10
    from (select current_user role_name) installer_role left join pg_roles r on r.rolname=installer_role.role_name union all
  select 'tabla candidata','absent',coalesce(to_regclass('public.direct_service_requests')::text,'absent'),to_regclass('public.direct_service_requests') is null,true,10 union all
  select 'tipo candidato','absent',coalesce(to_regtype('public.arauka_direct_request_status')::text,'absent'),to_regtype('public.arauka_direct_request_status') is null,true,10 union all
  select 'funciones candidatas','0',count(*)::text,count(*)=0,true,10
    from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where n.nspname='public' and p.proname in (
      'create_direct_service_request','respond_to_direct_service_request',
      'confirm_direct_service_agreement','cancel_direct_service_request',
      'set_direct_request_contact_consent','get_direct_request_shared_contact') union all
  select 'experiencias proveedor invalidas','0',count(*)::text,count(*)=0,true,10
    from public.account_experiences
    where (experience='maestro' and profile_kind not in ('professional','business'))
       or (experience='empresa' and profile_kind<>'company') union all
  select 'trabajos actuales','informativo',count(*)::text,true,false,20 from public.jobs union all
  select 'intereses actuales','informativo',count(*)::text,true,false,20 from public.interests union all
  select 'contactos privados actuales','informativo',count(*)::text,true,false,20 from public.private_contacts
),
expected_columns(table_schema,table_name,column_name,data_type) as (values
  ('public','profiles','id','uuid'),
  ('public','profiles','display_name','text'),
  ('public','profiles','company_name','text'),
  ('public','private_contacts','user_id','uuid'),
  ('public','private_contacts','phone','text'),
  ('public','account_experiences','user_id','uuid'),
  ('public','account_experiences','experience','USER-DEFINED'),
  ('public','account_experiences','profile_kind','USER-DEFINED'),
  ('auth','users','id','uuid')
),
column_checks as (
  select 'columna '||e.table_schema||'.'||e.table_name||'.'||e.column_name check_name,
         e.data_type expected,coalesce(c.data_type,'missing') observed,
         c.column_name is not null and c.data_type=e.data_type matches,true blocker,30 sort_order
  from expected_columns e left join information_schema.columns c
    on c.table_schema=e.table_schema and c.table_name=e.table_name and c.column_name=e.column_name
),
unique_contact_check as (
  select 'private_contacts.user_id unico' check_name,'exactamente 1 PK/UNIQUE' expected,
         count(*)::text observed,count(*)=1 matches,true blocker,30 sort_order
  from pg_constraint c join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
  where n.nspname='public' and t.relname='private_contacts' and c.contype in ('p','u')
    and pg_get_constraintdef(c.oid) like '%(user_id)%'
),
expected_enums(type_name,enum_label) as (values
  ('arauka_experience','cliente'),('arauka_experience','maestro'),('arauka_experience','empresa'),
  ('arauka_profile_kind','professional'),('arauka_profile_kind','business'),('arauka_profile_kind','company')
),
enum_checks as (
  select 'enum '||e.type_name||'.'||e.enum_label check_name,'present' expected,
         case when count(pe.enumlabel)=1 then 'present' else 'missing' end observed,
         count(pe.enumlabel)=1 matches,true blocker,40 sort_order
  from expected_enums e cross join (select oid from pg_namespace where nspname='public') pn
  left join pg_type pt on pt.typname=e.type_name and pt.typnamespace=pn.oid
  left join pg_enum pe on pe.enumtypid=pt.oid and pe.enumlabel=e.enum_label
  group by e.type_name,e.enum_label
),
expected_triggers(trigger_name,table_name,function_name) as (values
  ('trigger_job_update','jobs','validate_job_update'),
  ('trigger_interest_update','interests','validate_interest_update')
),
trigger_checks as (
  select 'trigger '||e.trigger_name check_name,
         'public.'||e.table_name||' -> public.'||e.function_name||'()' expected,
         coalesce(t.tgrelid::regclass::text||' -> '||p.oid::regprocedure::text,'missing') observed,
         t.oid is not null and cn.oid is not null and n.nspname='public' and c.relname=e.table_name
           and p.proname=e.function_name matches,true blocker,50 sort_order
  from expected_triggers e
  left join pg_trigger t on t.tgname=e.trigger_name and not t.tgisinternal
  left join pg_class c on c.oid=t.tgrelid
  left join pg_namespace cn on cn.oid=c.relnamespace and cn.nspname='public'
  left join pg_proc p on p.oid=t.tgfoid
  left join pg_namespace n on n.oid=p.pronamespace
),
expected_functions(signature) as (values
  ('public.get_shared_contact(uuid)'),
  ('public.validate_job_update()'),
  ('public.validate_interest_update()')
),
function_baselines as (
  select 'baseline funcion '||e.signature check_name,'registrar baseline; no comparar aun' expected,
         case when p.oid is null then 'missing'
              else 'signature='||p.oid::regprocedure::text||'; md5='||md5(pg_get_functiondef(p.oid)) end observed,
         null::boolean matches,false blocker,60 sort_order
  from expected_functions e
  left join pg_proc p on p.oid=to_regprocedure(e.signature)
),
trigger_baselines as (
  select 'baseline trigger '||e.trigger_name check_name,'registrar baseline; no comparar aun' expected,
         case when t.oid is null then 'missing'
              else 'table='||t.tgrelid::regclass::text||'; md5='||md5(pg_get_triggerdef(t.oid,true)) end observed,
         null::boolean matches,false blocker,60 sort_order
  from expected_triggers e
  left join pg_trigger t on t.tgname=e.trigger_name and not t.tgisinternal
),
legacy_policies as (
  select tablename,policyname,cmd,roles,qual,with_check,
         md5(concat_ws(chr(31),tablename,policyname,cmd,roles::text,
           coalesce(qual,'<null>'),coalesce(with_check,'<null>'))) policy_fingerprint
  from pg_policies
  where schemaname='public' and tablename in ('jobs','interests')
),
policy_baselines as (
  select 'baseline policy '||tablename||'.'||policyname check_name,
         'registrar baseline; no comparar aun' expected,
         'cmd='||cmd||'; roles='||roles::text||'; using='||coalesce(qual,'<null>')||
         '; with_check='||coalesce(with_check,'<null>')||'; md5='||policy_fingerprint observed,
         null::boolean matches,false blocker,70 sort_order
  from legacy_policies
),
policy_set_baseline as (
  select 'baseline conjunto policies jobs/interests' check_name,
         'registrar baseline; no comparar aun' expected,
         'count='||count(*)::text||'; md5='||coalesce(
           md5(string_agg(policy_fingerprint,',' order by tablename,policyname)),'<null>') observed,
         null::boolean matches,false blocker,80 sort_order
  from legacy_policies
),
all_rows as (
  select * from base_checks union all
  select * from column_checks union all
  select * from unique_contact_check union all
  select * from enum_checks union all
  select * from trigger_checks union all
  select * from function_baselines union all
  select * from trigger_baselines union all
  select * from policy_baselines union all
  select * from policy_set_baseline
),
result as (
  select check_name,expected,observed,matches,blocker,sort_order from all_rows
  union all
  select 'RESUMEN',
         count(*) filter(where blocker)||' controles bloqueantes; '||
           count(*) filter(where not blocker and matches is null)||' filas baseline',
         count(*) filter(where blocker and matches)||' bloqueantes aprobados; '||
           count(*) filter(where blocker and not matches)||' bloqueantes fallidos',
         coalesce(bool_and(matches) filter(where blocker),false),true,999
  from all_rows
)
select check_name,expected,observed,matches,blocker
from result
order by sort_order,case when check_name='RESUMEN' then 1 else 0 end,check_name;
