import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import test from 'node:test'

const read=path=>readFile(new URL(`../${path}`,import.meta.url),'utf8')
const migration=await read('supabase/migration_v0.9.4.2_directed_service_requests.sql')
const preflight=await read('supabase/tests/v0942_direct_requests_preflight.sql')
const consolidatedPreflight=await read('supabase/tests/v0942_direct_requests_preflight_consolidated.sql')
const postflight=await read('supabase/tests/v0942_direct_requests_postflight.sql')
const consolidatedPostflight=await read('supabase/tests/v0942_direct_requests_postflight_consolidated.sql')
const rollback=await read('supabase/tests/v0942_direct_requests_rollback.sql')
const harness=await read('scripts/test-v0942-supabase.mjs')

test('la candidata es transaccional y no modifica el flujo abierto',()=>{
  assert.match(migration,/^begin;/m);assert.match(migration,/commit;/)
  assert.match(migration,/create table public\.direct_service_requests/)
  assert.doesNotMatch(migration,/(?:alter|drop|truncate)\s+table\s+public\.(?:jobs|interests|reviews|private_contacts)/i)
  assert.doesNotMatch(migration,/create\s+(?:or replace\s+)?function\s+public\.(?:get_shared_contact|validate_job_update|validate_interest_update)/i)
})

test('los estados y sus fechas impiden combinaciones contradictorias',()=>{
  for(const state of ['pending_response','provider_accepted','rejected','agreement_confirmed','cancelled'])assert.match(migration,new RegExp(`'${state}'`))
  assert.match(migration,/constraint direct_request_state_consistency check\(/)
  for(const field of ['provider_responded_at','provider_accepted_at','provider_rejected_at','client_confirmed_at','agreement_confirmed_at','cancelled_at'])assert.match(migration,new RegExp(field))
})

test('la tabla es privada y usuarios normales no obtienen escritura directa',()=>{
  assert.match(migration,/alter table public\.direct_service_requests enable row level security/i)
  assert.match(migration,/auth\.uid\(\)=client_id or auth\.uid\(\)=provider_id/)
  assert.match(migration,/revoke all on table public\.direct_service_requests from public,anon,authenticated,service_role/i)
  assert.match(migration,/grant select on table public\.direct_service_requests to authenticated/i)
  assert.doesNotMatch(migration,/grant (?:insert|update|delete|all).*direct_service_requests.*authenticated/i)
})

test('crear exige capacidad real e idempotencia por cliente',()=>{
  assert.match(migration,/constraint direct_request_idempotency unique\(client_id,idempotency_key\)/)
  assert.match(migration,/e\.user_id=v_actor and e\.experience in \('cliente','empresa'\)/)
  assert.match(migration,/e\.user_id=p_provider_id and e\.experience in \('maestro','empresa'\)/)
  assert.match(migration,/on conflict\(client_id,idempotency_key\) do nothing/)
  assert.match(migration,/La clave de idempotencia ya fue usada con otros datos/)
  assert.doesNotMatch(migration,/is_professional/)
})

test('solo destinatario responde y solo cliente confirma',()=>{
  assert.match(migration,/v_request\.provider_id<>v_actor.*Solicitud no disponible para este prestador/s)
  assert.match(migration,/v_request\.client_id<>v_actor.*Solicitud no disponible para este cliente/s)
  assert.match(migration,/v_request\.status<>'pending_response'/)
  assert.match(migration,/v_request\.status<>'provider_accepted'/)
})

test('el contacto exige acuerdo y consentimiento de ambos participantes',()=>{
  assert.match(migration,/if v_request\.status<>'agreement_confirmed' then raise exception 'El acuerdo aun no esta confirmado'/)
  assert.match(migration,/r\.client_contact_consented_at is not null and r\.provider_contact_consented_at is not null/)
  assert.match(migration,/auth\.uid\(\) in \(r\.client_id,r\.provider_id\)/)
  assert.match(migration,/left join public\.private_contacts/)
  assert.doesNotMatch(migration,/grant select on (?:table )?public\.private_contacts/i)
})

test('todas las RPC usan definer endurecido y EXECUTE minimo',()=>{
  const functions=['create_direct_service_request','respond_to_direct_service_request','confirm_direct_service_agreement','cancel_direct_service_request','set_direct_request_contact_consent','get_direct_request_shared_contact']
  assert.equal((migration.match(/security definer/g)??[]).length,functions.length)
  assert.equal((migration.match(/set search_path=pg_catalog,public,pg_temp/g)??[]).length,functions.length)
  assert.equal((migration.match(/set row_security=off/g)??[]).length,functions.length)
  for(const name of functions){
    assert.match(migration,new RegExp(`alter function public\\.${name}\\(`))
    assert.match(migration,new RegExp(`revoke all on function public\\.${name}\\(`))
    assert.match(migration,new RegExp(`grant execute on function public\\.${name}\\([^;]+to authenticated`))
  }
  assert.doesNotMatch(migration,/grant execute on function[^;]+to (?:anon|service_role)/i)
})

test('preflight y postflight son exclusivamente de lectura',()=>{
  const mutatingStatement=/^\s*(?:insert\s+into|update\s+\S+\s+set|delete\s+from|truncate\b|alter\s+(?:table|function|type)|drop\s+(?:table|function|type)|create\s+(?:table|function|type|policy)|grant\s|revoke\s)/im
  for(const sql of [preflight,postflight])assert.doesNotMatch(sql,mutatingStatement)
  assert.match(preflight,/tabla candidata','absent'/)
  assert.match(postflight,/authenticated_direct_write_denied_ok/)
  assert.match(postflight,/premature_contact_consents/)
})

test('preflight valida todas las dependencias que consumen las RPC',()=>{
  assert.doesNotMatch(preflight,/\bcurrent_role\b/i)
  assert.match(preflight,/\) installer_role left join pg_roles r on r\.rolname=installer_role\.role_name/)
  for(const [table,column] of [
    ['profiles','display_name'],['profiles','company_name'],['private_contacts','phone'],
    ['account_experiences','experience'],['account_experiences','profile_kind'],['users','id']
  ]) assert.match(preflight,new RegExp(`'${table}','${column}'`))
  for(const fn of ['auth.uid()','gen_random_uuid()','get_shared_contact(uuid)'])
    assert.ok(preflight.includes(fn))
  for(const label of ['cliente','maestro','empresa','professional','business','company'])
    assert.match(preflight,new RegExp(`'${label}'`))
  assert.match(preflight,/private_contacts_user_id_unique_ok/)
})

test('postflight comprueba contrato, ACL, policy y ausencia de columnas privadas',()=>{
  assert.match(postflight,/result_contract_ok/)
  assert.match(postflight,/exactly_six_signatures_ok/)
  assert.match(postflight,/public_execute_denied_ok/)
  assert.match(postflight,/only_participant_select_policy_ok/)
  assert.match(postflight,/participant_predicate_ok/)
  assert.match(postflight,/no_private_contact_or_document_columns_ok/)
  assert.match(postflight,/authenticated_type_usage_ok/)
})

test('preflight y postflight comparan el contenido de policies heredadas',()=>{
  for(const sql of [preflight,postflight]){
    assert.match(sql,/policy_fingerprint/)
    assert.match(sql,/legacy_policy_set_fingerprint/)
    assert.match(sql,/roles::text/)
    assert.match(sql,/coalesce\(qual,'<null>'\)/)
    assert.match(sql,/coalesce\(with_check,'<null>'\)/)
    assert.match(sql,/md5\(pg_get_functiondef\(p\.oid\)\) definition_fingerprint/)
    assert.match(sql,/md5\(pg_get_triggerdef\(t\.oid,true\)\) trigger_definition_fingerprint/)
  }
})

test('preflight consolidado es una sola consulta de lectura con baselines no aprobados',()=>{
  const mutatingStatement=/^\s*(?:insert\s+into|update\s+\S+\s+set|delete\s+from|truncate\b|alter\s+(?:table|function|type)|drop\s+(?:table|function|type)|create\s+(?:table|function|type|policy)|grant\s|revoke\s|call\s|do\s|notify\s)/im
  assert.doesNotMatch(consolidatedPreflight,mutatingStatement)
  assert.equal((consolidatedPreflight.match(/;\s*$/gm)??[]).length,1)
  for(const column of ['check_name','expected','observed','matches','blocker'])
    assert.match(consolidatedPreflight,new RegExp(`\\b${column}\\b`))
  assert.match(consolidatedPreflight,/null::boolean matches,false blocker/)
  assert.match(consolidatedPreflight,/md5\(concat_ws\(chr\(31\),tablename,policyname,cmd,roles::text/)
  assert.match(consolidatedPreflight,/md5\(string_agg\(policy_fingerprint,',' order by tablename,policyname\)\)/)
  assert.match(consolidatedPreflight,/md5\(pg_get_functiondef\(p\.oid\)\)/)
  assert.match(consolidatedPreflight,/md5\(pg_get_triggerdef\(t\.oid,true\)\)/)
  assert.match(consolidatedPreflight,/select 'RESUMEN'/)
})

test('postflight consolidado conserva todos los controles en una consulta de lectura',()=>{
  const mutatingStatement=/^\s*(?:insert\s+into|update\s+\S+\s+set|delete\s+from|truncate\b|alter\s+(?:table|function|type)|drop\s+(?:table|function|type)|create\s+(?:table|function|type|policy)|grant\s|revoke\s|call\s|do\s|notify\s)/im
  assert.doesNotMatch(consolidatedPostflight,mutatingStatement)
  assert.equal((consolidatedPostflight.match(/;\s*$/gm)??[]).length,1)
  for(const rpc of ['create_direct_service_request','respond_to_direct_service_request','confirm_direct_service_agreement','cancel_direct_service_request','set_direct_request_contact_consent','get_direct_request_shared_contact'])
    assert.match(consolidatedPostflight,new RegExp(rpc))
  for(const check of ['SECURITY DEFINER','configuracion segura','propietario confiable','PUBLIC EXECUTE','authenticated escritura directa','policy predicado participantes','columnas privadas ausentes','consentimientos prematuros'])
    assert.match(consolidatedPostflight,new RegExp(check))
  assert.match(consolidatedPostflight,/null::boolean matches,false blocker/)
  assert.match(consolidatedPostflight,/md5\(concat_ws\(chr\(31\),tablename,policyname,cmd,roles::text/)
  assert.match(consolidatedPostflight,/md5\(string_agg\(policy_fingerprint,',' order by tablename,policyname\)\)/)
  assert.match(consolidatedPostflight,/select 'RESUMEN'/)
})

test('postflight consolidado convierte tipos internos char antes de concatenarlos',()=>{
  assert.match(consolidatedPostflight,/'type='\|\|i\.contype::text\|\|'; definition='/)
  assert.match(consolidatedPostflight,/conname\|\|'='\|\|confdeltype::text/)
  assert.match(consolidatedPostflight,/bool_and\(confdeltype::text='c'\)/)
  assert.doesNotMatch(consolidatedPostflight,/\|\|\s*(?:i\.)?contype(?!::text)/)
  assert.doesNotMatch(consolidatedPostflight,/\|\|\s*confdeltype(?!::text)/)
  for(const catalogChar of ['confupdtype','prokind','typtype','provolatile'])
    assert.doesNotMatch(consolidatedPostflight,new RegExp(`\\|\\|\\s*${catalogChar}(?!::text)`))
})

test('rollback se bloquea ante cualquier solicitud y no toca tablas heredadas',()=>{
  assert.match(rollback,/exists\(select 1 from public\.direct_service_requests\)/)
  assert.match(rollback,/Rollback bloqueado: existen solicitudes dirigidas/)
  assert.doesNotMatch(rollback,/drop table if exists public\.(?:jobs|interests|reviews|private_contacts)/i)
  assert.doesNotMatch(rollback,/\b(?:delete|truncate)\b/i)
})

test('la migracion no incorpora adjuntos ni datos de contacto publicos',()=>{
  const table=migration.slice(migration.indexOf('create table public.direct_service_requests'),migration.indexOf('create index direct_requests_client_idx'))
  for(const forbidden of ['phone','email','address','tax_id','document','attachment','image_path'])assert.doesNotMatch(table,new RegExp(forbidden,'i'))
})

test('el arnes autenticado conserva proteccion de Staging y cubre actores reales',()=>{
  assert.match(harness,/const STAGING_PROJECT_REF='qviiiomipsulvjpstyzw'/)
  assert.match(harness,/const PRODUCTION_PROJECT_REF='cauuoaybftotrnuigjum'/)
  assert.match(harness,/validateRemoteTestEnvironment\(process\.env,\{/)
  assert.match(harness,/requiredProjectRef:STAGING_PROJECT_REF/)
  assert.match(harness,/forbiddenProjectRef:PRODUCTION_PROJECT_REF/)
  assert.ok(harness.indexOf('validateRemoteTestEnvironment(process.env)')<harness.indexOf('createClient(url,serviceKey'))
  for(const kind of ['cliente','profesional','negocio','empresa','tercero'])assert.match(harness,new RegExp(`createActor\\('${kind}'`))
  for(const operation of ['create_direct_service_request','respond_to_direct_service_request','confirm_direct_service_agreement','set_direct_request_contact_consent','get_direct_request_shared_contact','cancel_direct_service_request'])assert.match(harness,new RegExp(operation))
  assert.match(harness,/Regresión mínima del marketplace abierto existente/)
  assert.match(harness,/arauka_test_run_id:runId/)
  assert.match(harness,/user\?\.user_metadata\?\.arauka_test_run_id!==runId/)
  assert.match(harness,/Solicitud ficticia del run \$\{runId\}/)
  assert.match(harness,/title:`Trabajo ficticio \$\{runId\}`/)
  assert.doesNotMatch(harness,/console\.(?:log|error)\([^\n]*(?:password|anonKey|serviceKey|phone)/)
})
