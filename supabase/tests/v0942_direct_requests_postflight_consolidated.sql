-- SOLO LECTURA. Postflight consolidado posterior a v0.9.4.2.
-- Las huellas heredadas son baseline pendiente: matches=NULL hasta compararlas
-- localmente con preflight_v0942_baseline.csv.
with
target_table as (
  select c.oid,c.relrowsecurity,c.relacl,c.relowner
  from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='public' and c.relname='direct_service_requests' and c.relkind='r'
),
object_checks(check_name,expected,observed,matches,blocker,sort_order) as (
  select 'tabla direct_service_requests','present',coalesce(to_regclass('public.direct_service_requests')::text,'missing'),to_regclass('public.direct_service_requests') is not null,true,10 union all
  select 'tipo arauka_direct_request_status','present',coalesce(to_regtype('public.arauka_direct_request_status')::text,'missing'),to_regtype('public.arauka_direct_request_status') is not null,true,10 union all
  select 'flujo heredado jobs','present',coalesce(to_regclass('public.jobs')::text,'missing'),to_regclass('public.jobs') is not null,true,10 union all
  select 'flujo heredado interests','present',coalesce(to_regclass('public.interests')::text,'missing'),to_regclass('public.interests') is not null,true,10 union all
  select 'flujo heredado get_shared_contact(uuid)','present',coalesce(to_regprocedure('public.get_shared_contact(uuid)')::text,'missing'),to_regprocedure('public.get_shared_contact(uuid)') is not null,true,10
),
table_checks as (
  select 'RLS direct_service_requests','enabled' expected,
         coalesce(t.relrowsecurity::text,'table missing') observed,
         coalesce(t.relrowsecurity,false) matches,true blocker,20 sort_order from (select 1) seed left join target_table t on true
  union all
  select 'anon SELECT directo','denied',
         coalesce(has_table_privilege('anon',t.oid,'SELECT')::text,'table missing'),
         coalesce(not has_table_privilege('anon',t.oid,'SELECT'),false),true,20 from (select 1) seed left join target_table t on true
  union all
  select 'service_role SELECT directo','denied',
         coalesce(has_table_privilege('service_role',t.oid,'SELECT')::text,'table missing'),
         coalesce(not has_table_privilege('service_role',t.oid,'SELECT'),false),true,20 from (select 1) seed left join target_table t on true
  union all
  select 'authenticated SELECT directo','granted',
         coalesce(has_table_privilege('authenticated',t.oid,'SELECT')::text,'table missing'),
         coalesce(has_table_privilege('authenticated',t.oid,'SELECT'),false),true,20 from (select 1) seed left join target_table t on true
  union all
  select 'authenticated escritura directa','INSERT UPDATE DELETE denied',
         case when t.oid is null then 'table missing' else concat_ws(', ',
           'insert='||has_table_privilege('authenticated',t.oid,'INSERT')::text,
           'update='||has_table_privilege('authenticated',t.oid,'UPDATE')::text,
           'delete='||has_table_privilege('authenticated',t.oid,'DELETE')::text) end,
         coalesce(not (has_table_privilege('authenticated',t.oid,'INSERT') or
           has_table_privilege('authenticated',t.oid,'UPDATE') or
           has_table_privilege('authenticated',t.oid,'DELETE')),false),true,20
    from (select 1) seed left join target_table t on true
  union all
  select 'PUBLIC privilegios directos tabla','none',
         case when t.oid is null then 'table missing' else count(acl.privilege_type)::text end,
         t.oid is not null and count(acl.privilege_type)=0,true,20
    from (select 1) seed left join target_table t on true
    left join lateral aclexplode(coalesce(t.relacl,acldefault('r',t.relowner))) acl
      on acl.grantee=0
    group by t.oid
),
policy_inventory as (
  select policyname,cmd,roles,qual,with_check
  from pg_policies where schemaname='public' and tablename='direct_service_requests'
),
policy_checks as (
  select 'policy unica de participantes','exactly 1 SELECT policy',
         count(*)::text,count(*)=1 and bool_and(cmd='SELECT'),true,30
  from policy_inventory
  union all
  select 'policy roles participantes','{authenticated}',
         coalesce(string_agg(roles::text,',' order by policyname),'missing'),
         count(*)=1 and bool_and(roles=array['authenticated']::name[]),true,30
  from policy_inventory
  union all
  select 'policy predicado participantes','((auth.uid() = client_id) OR (auth.uid() = provider_id))',
         coalesce(string_agg(coalesce(qual,'<null>'),',' order by policyname),'missing'),
         count(*)=1 and bool_and(qual='((auth.uid() = client_id) OR (auth.uid() = provider_id))'),true,30
  from policy_inventory
  union all
  select 'policy sin WITH CHECK','<null>',
         coalesce(string_agg(coalesce(with_check,'<null>'),',' order by policyname),'missing'),
         count(*)=1 and bool_and(with_check is null),true,30
  from policy_inventory
),
expected_functions(name,args,result_type,signature) as (values
  ('create_direct_service_request','uuid, text, text, text, text, uuid','uuid','public.create_direct_service_request(uuid,text,text,text,text,uuid)'),
  ('respond_to_direct_service_request','uuid, text','arauka_direct_request_status','public.respond_to_direct_service_request(uuid,text)'),
  ('confirm_direct_service_agreement','uuid','arauka_direct_request_status','public.confirm_direct_service_agreement(uuid)'),
  ('cancel_direct_service_request','uuid','arauka_direct_request_status','public.cancel_direct_service_request(uuid)'),
  ('set_direct_request_contact_consent','uuid, boolean','void','public.set_direct_request_contact_consent(uuid,boolean)'),
  ('get_direct_request_shared_contact','uuid','TABLE(display_name text, phone text)','public.get_direct_request_shared_contact(uuid)')
),
installed_functions as (
  select p.oid,p.proname,oidvectortypes(p.proargtypes) args,p.prosecdef,p.proconfig,p.proacl,p.proowner,
         r.rolname owner_name,(r.rolsuper or r.rolbypassrls) owner_bypasses_rls,
         pg_get_function_result(p.oid) result_type
  from pg_proc p join pg_namespace n on n.oid=p.pronamespace join pg_roles r on r.oid=p.proowner
  where n.nspname='public' and p.proname in (select name from expected_functions)
),
function_inventory as (
  select e.*,i.oid,i.prosecdef,i.proconfig,i.proacl,i.proowner,i.owner_name,i.owner_bypasses_rls,i.result_type installed_result,
         i.oid::regprocedure::text installed_signature
  from expected_functions e left join installed_functions i on i.proname=e.name and i.args=e.args
),
function_checks as (
  select 'RPC firma '||signature,signature,coalesce(installed_signature,'missing'),oid is not null,true,40 from function_inventory
  union all
  select 'RPC retorno '||signature,result_type,coalesce(installed_result,'missing'),coalesce(installed_result=result_type,false),true,40 from function_inventory
  union all
  select 'RPC SECURITY DEFINER '||signature,'true',coalesce(prosecdef::text,'missing'),coalesce(prosecdef,false),true,40 from function_inventory
  union all
  select 'RPC configuracion segura '||signature,'search_path=pg_catalog, public, pg_temp; row_security=off',
         coalesce(proconfig::text,'missing'),coalesce(proconfig @> array['search_path=pg_catalog, public, pg_temp','row_security=off'],false),true,40 from function_inventory
  union all
  select 'RPC propietario confiable '||signature,'not API role and BYPASSRLS',
         coalesce(owner_name||'; bypass='||owner_bypasses_rls::text,'missing'),
         coalesce(owner_name not in ('anon','authenticated','service_role') and owner_bypasses_rls,false),true,40 from function_inventory
  union all
  select 'RPC authenticated EXECUTE '||signature,'granted',coalesce(has_function_privilege('authenticated',oid,'EXECUTE')::text,'missing'),
         coalesce(has_function_privilege('authenticated',oid,'EXECUTE'),false),true,40 from function_inventory
  union all
  select 'RPC anon EXECUTE '||signature,'denied',coalesce(has_function_privilege('anon',oid,'EXECUTE')::text,'missing'),
         coalesce(not has_function_privilege('anon',oid,'EXECUTE'),false),true,40 from function_inventory
  union all
  select 'RPC service_role EXECUTE '||signature,'denied',coalesce(has_function_privilege('service_role',oid,'EXECUTE')::text,'missing'),
         coalesce(not has_function_privilege('service_role',oid,'EXECUTE'),false),true,40 from function_inventory
  union all
  select 'RPC PUBLIC EXECUTE '||signature,'denied',
         case when oid is null then 'missing' else exists(select 1 from aclexplode(coalesce(proacl,acldefault('f',proowner))) acl where acl.grantee=0 and acl.privilege_type='EXECUTE')::text end,
         oid is not null and not exists(select 1 from aclexplode(coalesce(proacl,acldefault('f',proowner))) acl where acl.grantee=0 and acl.privilege_type='EXECUTE'),true,40
    from function_inventory
),
function_set_check as (
  select 'conjunto exacto RPC v0.9.4.2' check_name,'6 signatures' expected,count(*)::text observed,
         count(*)=6 matches,true blocker,40 sort_order from installed_functions
),
expected_enum(enum_label,enum_order) as (values
  ('pending_response',1::real),('provider_accepted',2::real),('rejected',3::real),
  ('agreement_confirmed',4::real),('cancelled',5::real)
),
installed_enum as (
  select e.enumlabel,e.enumsortorder
  from pg_enum e join pg_type t on t.oid=e.enumtypid join pg_namespace n on n.oid=t.typnamespace
  where n.nspname='public' and t.typname='arauka_direct_request_status'
),
enum_checks as (
  select 'enum estado '||e.enum_label check_name,e.enum_order::text expected,
         coalesce(i.enumsortorder::text,'missing') observed,
         i.enumlabel is not null and i.enumsortorder=e.enum_order matches,true blocker,50 sort_order
  from expected_enum e left join installed_enum i on i.enumlabel=e.enum_label
  union all
  select 'conjunto exacto estados','5 labels',count(*)::text,count(*)=5,true,50 from installed_enum
),
type_checks(check_name,expected,observed,matches,blocker,sort_order) as (
  select 'authenticated USAGE enum','granted',has_type_privilege('authenticated','public.arauka_direct_request_status','USAGE')::text,has_type_privilege('authenticated','public.arauka_direct_request_status','USAGE'),true,50 union all
  select 'anon USAGE enum','denied',has_type_privilege('anon','public.arauka_direct_request_status','USAGE')::text,not has_type_privilege('anon','public.arauka_direct_request_status','USAGE'),true,50 union all
  select 'service_role USAGE enum','denied',has_type_privilege('service_role','public.arauka_direct_request_status','USAGE')::text,not has_type_privilege('service_role','public.arauka_direct_request_status','USAGE'),true,50
),
constraint_inventory as (
  select c.conname,c.contype,c.confdeltype,pg_get_constraintdef(c.oid) definition
  from pg_constraint c join pg_class t on t.oid=c.conrelid join pg_namespace n on n.oid=t.relnamespace
  where n.nspname='public' and t.relname='direct_service_requests'
),
expected_constraints(conname,contype) as (values
  ('direct_service_requests_pkey','p'),
  ('direct_service_requests_client_id_fkey','f'),
  ('direct_service_requests_provider_id_fkey','f'),
  ('direct_request_idempotency','u'),
  ('direct_request_distinct_participants','c'),
  ('direct_request_state_consistency','c'),
  ('direct_service_requests_request_type_check','c'),
  ('direct_service_requests_description_check','c'),
  ('direct_service_requests_category_check','c'),
  ('direct_service_requests_locality_check','c')
),
constraint_checks as (
  select 'restriccion '||e.conname check_name,'type='||e.contype expected,
         coalesce('type='||i.contype::text||'; definition='||i.definition,'missing') observed,
         i.conname is not null and i.contype::text=e.contype matches,true blocker,60 sort_order
  from expected_constraints e left join constraint_inventory i on i.conname=e.conname
  union all
  select 'conjunto exacto restricciones','10 constraints',count(*)::text,count(*)=10,true,60 from constraint_inventory
  union all
  select 'FK participantes ON DELETE','both CASCADE',
         coalesce(string_agg(conname||'='||confdeltype::text,',' order by conname),'missing'),
         count(*)=2 and bool_and(confdeltype::text='c'),true,60
  from constraint_inventory where conname in ('direct_service_requests_client_id_fkey','direct_service_requests_provider_id_fkey')
),
privacy_check as (
  select 'columnas privadas ausentes' check_name,'no email/phone/RUT/tax/document/storage columns' expected,
         coalesce(array_agg(column_name order by ordinal_position) filter(where column_name in
           ('email','phone','rut','tax_address','representative','document','storage_path'))::text,'{}') observed,
         array_agg(column_name order by ordinal_position) filter(where column_name in
           ('email','phone','rut','tax_address','representative','document','storage_path')) is null matches,
         true blocker,70 sort_order
  from information_schema.columns where table_schema='public' and table_name='direct_service_requests'
),
data_summary as (
  select count(*) total_requests,
         count(*) filter(where client_id=provider_id) invalid_same_participant,
         count(*) filter(where status='agreement_confirmed' and agreement_confirmed_at is null) invalid_confirmed,
         count(*) filter(where status<>'agreement_confirmed' and
           (client_contact_consented_at is not null or provider_contact_consented_at is not null)) premature_contact_consents
  from public.direct_service_requests
),
data_checks(check_name,expected,observed,matches,blocker,sort_order) as (
  select 'solicitudes instaladas','informativo',total_requests::text,true,false,80 from data_summary union all
  select 'participantes iguales','0',invalid_same_participant::text,invalid_same_participant=0,true,80 from data_summary union all
  select 'acuerdos confirmados invalidos','0',invalid_confirmed::text,invalid_confirmed=0,true,80 from data_summary union all
  select 'consentimientos prematuros','0',premature_contact_consents::text,premature_contact_consents=0,true,80 from data_summary
),
expected_legacy_triggers(trigger_name,table_name,function_name) as (values
  ('trigger_job_update','jobs','validate_job_update'),
  ('trigger_interest_update','interests','validate_interest_update')
),
legacy_trigger_checks as (
  select 'trigger heredado '||e.trigger_name check_name,
         'public.'||e.table_name||' -> public.'||e.function_name||'()' expected,
         coalesce(t.tgrelid::regclass::text||' -> '||p.oid::regprocedure::text,'missing') observed,
         t.oid is not null and cn.nspname='public' and c.relname=e.table_name
           and pn.nspname='public' and p.proname=e.function_name matches,true blocker,90 sort_order
  from expected_legacy_triggers e
  left join pg_trigger t on t.tgname=e.trigger_name and not t.tgisinternal
  left join pg_class c on c.oid=t.tgrelid left join pg_namespace cn on cn.oid=c.relnamespace
  left join pg_proc p on p.oid=t.tgfoid left join pg_namespace pn on pn.oid=p.pronamespace
),
expected_legacy_functions(signature) as (values
  ('public.get_shared_contact(uuid)'),
  ('public.validate_job_update()'),
  ('public.validate_interest_update()')
),
legacy_function_baselines as (
  select 'baseline funcion '||e.signature check_name,'comparar con baseline local' expected,
         case when p.oid is null then 'missing'
              else 'signature='||p.oid::regprocedure::text||'; md5='||md5(pg_get_functiondef(p.oid)) end observed,
         null::boolean matches,false blocker,100 sort_order
  from expected_legacy_functions e left join pg_proc p on p.oid=to_regprocedure(e.signature)
),
legacy_trigger_baselines as (
  select 'baseline trigger '||e.trigger_name check_name,'comparar con baseline local' expected,
         case when t.oid is null then 'missing'
              else 'table='||t.tgrelid::regclass::text||'; md5='||md5(pg_get_triggerdef(t.oid,true)) end observed,
         null::boolean matches,false blocker,100 sort_order
  from expected_legacy_triggers e left join pg_trigger t on t.tgname=e.trigger_name and not t.tgisinternal
),
legacy_policies as (
  select tablename,policyname,cmd,roles,qual,with_check,
         md5(concat_ws(chr(31),tablename,policyname,cmd,roles::text,
           coalesce(qual,'<null>'),coalesce(with_check,'<null>'))) policy_fingerprint
  from pg_policies where schemaname='public' and tablename in ('jobs','interests')
),
legacy_policy_baselines as (
  select 'baseline policy '||tablename||'.'||policyname check_name,'comparar con baseline local' expected,
         'cmd='||cmd||'; roles='||roles::text||'; using='||coalesce(qual,'<null>')||
           '; with_check='||coalesce(with_check,'<null>')||'; md5='||policy_fingerprint observed,
         null::boolean matches,false blocker,110 sort_order
  from legacy_policies
),
legacy_policy_set_baseline as (
  select 'baseline conjunto policies jobs/interests' check_name,'comparar con baseline local' expected,
         'count='||count(*)::text||'; md5='||coalesce(
           md5(string_agg(policy_fingerprint,',' order by tablename,policyname)),'<null>') observed,
         null::boolean matches,false blocker,120 sort_order
  from legacy_policies
),
all_rows as (
  select * from object_checks union all
  select * from table_checks union all
  select * from policy_checks union all
  select * from function_checks union all
  select * from function_set_check union all
  select * from enum_checks union all
  select * from type_checks union all
  select * from constraint_checks union all
  select * from privacy_check union all
  select * from data_checks union all
  select * from legacy_trigger_checks union all
  select * from legacy_function_baselines union all
  select * from legacy_trigger_baselines union all
  select * from legacy_policy_baselines union all
  select * from legacy_policy_set_baseline
),
result as (
  select check_name,expected,observed,matches,blocker,sort_order from all_rows
  union all
  select 'RESUMEN',
         count(*) filter(where blocker)||' controles bloqueantes; '||
           count(*) filter(where not blocker and matches is null)||' huellas pendientes de comparar',
         count(*) filter(where blocker and matches)||' aprobados; '||
           count(*) filter(where blocker and not matches)||' fallidos',
         coalesce(bool_and(matches) filter(where blocker),false),true,999
  from all_rows
)
select check_name,expected,observed,matches,blocker
from result
order by sort_order,case when check_name='RESUMEN' then 1 else 0 end,check_name;
