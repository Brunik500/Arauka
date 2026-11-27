// PRUEBA REMOTA EXPLICITA. No ejecutar hasta instalar v0.9.4.2 en Staging y autorizar el ensayo.
import {createClient} from '@supabase/supabase-js'
import assert from 'node:assert/strict'
import {validateRemoteTestEnvironment} from './v09-test-safety.mjs'
import {createDiagnosticFetch,safeFailureMessage} from './v09-network-diagnostics.mjs'

const STAGING_PROJECT_REF='qviiiomipsulvjpstyzw'
const PRODUCTION_PROJECT_REF='cauuoaybftotrnuigjum'
const {url,anonKey,serviceKey}=validateRemoteTestEnvironment(process.env,{
  requiredProjectRef:STAGING_PROJECT_REF,
  forbiddenProjectRef:PRODUCTION_PROJECT_REF
})
const transport=createDiagnosticFetch({timeoutMs:20000})
const options={global:{fetch:transport.fetch},auth:{persistSession:false,autoRefreshToken:false}}
const admin=createClient(url,serviceKey,options)
const anonymous=createClient(url,anonKey,options)
const created=new Map()
const runId=crypto.randomUUID()
const password=`Test-${crypto.randomUUID()}-aA1!`
const email=kind=>`arauka-v0942-${runId}-${kind}-${crypto.randomUUID()}@example.invalid`

async function createActor(kind,initialExperience){
  const address=email(kind)
  const result=await admin.auth.admin.createUser({
    email:address,password,email_confirm:true,
    user_metadata:{display_name:`Prueba ${kind}`,initial_experience:initialExperience,arauka_test_run_id:runId,arauka_test_kind:kind}
  })
  if(result.error)throw new Error(safeFailureMessage(`createUser(${kind})`,result.error,transport.snapshot()))
  created.set(result.data.user.id,address)
  const client=createClient(url,anonKey,options)
  const signed=await client.auth.signInWithPassword({email:address,password})
  if(signed.error)throw signed.error
  if(initialExperience==='company'){
    const activation=await client.rpc('complete_initial_company_activation')
    if(activation.error)throw activation.error
  }
  return {id:result.data.user.id,client}
}

async function expectDenied(label,promise){const result=await promise;assert.ok(result.error,`${label}: debía ser denegado`)}
async function createRequest(client,providerId,key,suffix){
  const result=await client.rpc('create_direct_service_request',{
    p_provider_id:providerId,p_request_type:`Ensayo v0942 ${suffix}`,
    p_description:`Solicitud ficticia del run ${runId}, caso ${suffix}, suficientemente extensa para el ensayo autenticado.`,
    p_category:'Otros',p_locality:'Villarrica',p_idempotency_key:key
  })
  if(result.error)throw result.error
  return result.data
}

async function main(){
  const settings=await transport.fetch(`${url}/auth/v1/settings`,{headers:{apikey:anonKey}})
  if(!settings.ok)throw new Error(`Preflight público: HTTP ${settings.status}`)
  const listed=await admin.auth.admin.listUsers({page:1,perPage:1})
  if(listed.error)throw new Error(safeFailureMessage('Preflight administrativo',listed.error,transport.snapshot()))
  console.log(`Run ficticio ARAUKA v0.9.4.2: ${runId}`)

  const client=await createActor('cliente','client')
  const professional=await createActor('profesional','professional')
  const business=await createActor('negocio','business')
  const company=await createActor('empresa','company')
  const outsider=await createActor('tercero','client')

  const key=crypto.randomUUID()
  const requestId=await createRequest(client.client,professional.id,key,'principal')
  const retriedId=await createRequest(client.client,professional.id,key,'principal')
  assert.equal(retriedId,requestId,'el reintento debe devolver la misma solicitud')
  await expectDenied('misma clave con otros datos',client.client.rpc('create_direct_service_request',{
    p_provider_id:professional.id,p_request_type:'Otro servicio',p_description:'Descripción diferente suficientemente extensa para conflicto.',
    p_category:'Otros',p_locality:'Villarrica',p_idempotency_key:key
  }))

  await expectDenied('anon no lista solicitudes',anonymous.from('direct_service_requests').select('id'))
  const thirdRead=await outsider.client.from('direct_service_requests').select('id').eq('id',requestId)
  if(thirdRead.error)throw thirdRead.error
  assert.equal(thirdRead.data.length,0,'un tercero autenticado no debe ver la solicitud')
  await expectDenied('cliente no acepta por prestador',client.client.rpc('respond_to_direct_service_request',{p_request_id:requestId,p_decision:'accept'}))
  await expectDenied('tercero no responde',outsider.client.rpc('respond_to_direct_service_request',{p_request_id:requestId,p_decision:'reject'}))

  const accepted=await professional.client.rpc('respond_to_direct_service_request',{p_request_id:requestId,p_decision:'accept'})
  if(accepted.error)throw accepted.error
  assert.equal(accepted.data,'provider_accepted')
  await expectDenied('prestador no confirma por cliente',professional.client.rpc('confirm_direct_service_agreement',{p_request_id:requestId}))
  await expectDenied('contacto no se consiente antes del acuerdo',client.client.rpc('set_direct_request_contact_consent',{p_request_id:requestId,p_consent:true}))

  const confirmed=await client.client.rpc('confirm_direct_service_agreement',{p_request_id:requestId})
  if(confirmed.error)throw confirmed.error
  assert.equal(confirmed.data,'agreement_confirmed')
  const earlyContact=await professional.client.rpc('get_direct_request_shared_contact',{p_request_id:requestId})
  if(earlyContact.error)throw earlyContact.error
  assert.equal(earlyContact.data.length,0,'el contacto sigue bloqueado sin doble consentimiento')

  for(const [actor,phone] of [[client,'+56911111111'],[professional,'+56922222222']]){
    const saved=await actor.client.from('private_contacts').insert({user_id:actor.id,phone})
    if(saved.error)throw saved.error
  }
  const clientConsent=await client.client.rpc('set_direct_request_contact_consent',{p_request_id:requestId,p_consent:true})
  if(clientConsent.error)throw clientConsent.error
  const providerConsent=await professional.client.rpc('set_direct_request_contact_consent',{p_request_id:requestId,p_consent:true})
  if(providerConsent.error)throw providerConsent.error
  const shared=await professional.client.rpc('get_direct_request_shared_contact',{p_request_id:requestId})
  if(shared.error)throw shared.error
  assert.equal(shared.data?.[0]?.phone,'+56911111111')

  const businessRequest=await createRequest(client.client,business.id,crypto.randomUUID(),'negocio')
  const businessAccept=await business.client.rpc('respond_to_direct_service_request',{p_request_id:businessRequest,p_decision:'accept'})
  if(businessAccept.error)throw businessAccept.error
  const cancelled=await client.client.rpc('cancel_direct_service_request',{p_request_id:businessRequest})
  if(cancelled.error)throw cancelled.error
  assert.equal(cancelled.data,'cancelled')

  const companyRequest=await createRequest(client.client,company.id,crypto.randomUUID(),'empresa')
  const companyReject=await company.client.rpc('respond_to_direct_service_request',{p_request_id:companyRequest,p_decision:'reject'})
  if(companyReject.error)throw companyReject.error
  assert.equal(companyReject.data,'rejected')

  const pending=await createRequest(client.client,professional.id,crypto.randomUUID(),'cancelación')
  const pendingCancel=await client.client.rpc('cancel_direct_service_request',{p_request_id:pending})
  if(pendingCancel.error)throw pendingCancel.error

  // Regresión mínima del marketplace abierto existente.
  const openJob=await client.client.from('jobs').insert({client_id:client.id,title:`Trabajo ficticio ${runId}`,description:`Descripción ficticia del run ${runId} suficientemente extensa para comprobar compatibilidad.`,category:'Otros',locality:'Villarrica'}).select('id').single()
  if(openJob.error)throw openJob.error
  const interest=await professional.client.from('interests').insert({job_id:openJob.data.id,pro_id:professional.id,note:'Respuesta ficticia suficientemente extensa'}).select('id').single()
  if(interest.error)throw interest.error

  console.log('ARAUKA v0.9.4.2: matriz autenticada aprobada en ensayo.')
}

try{await main()}finally{
  for(const [id,address] of [...created.entries()].reverse()){
    const lookup=await admin.auth.admin.getUserById(id)
    const user=lookup.data?.user
    if(lookup.error||user?.id!==id||user?.email!==address||user?.user_metadata?.arauka_test_run_id!==runId||!address.startsWith(`arauka-v0942-${runId}-`)){
      console.error(`Limpieza omitida para UUID ficticio ${id}: identidad de run no coincide`);continue
    }
    const removed=await admin.auth.admin.deleteUser(id)
    if(removed.error)console.error(`No fue posible limpiar UUID ficticio ${id}: HTTP ${removed.error.status??'desconocido'}`)
  }
}
