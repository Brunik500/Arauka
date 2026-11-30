import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import test from 'node:test'

const app=await readFile(new URL('../src/App.tsx',import.meta.url),'utf8')
const consentFlow=app.slice(app.indexOf('async function setDirectContactConsent'),app.indexOf('async function readNotification'))
const inbox=app.slice(app.indexOf("function renderDirectInbox"),app.indexOf('function renderJobs'))

test('carga y muestra ambos consentimientos solo para acuerdos confirmados',()=>{
  assert.match(app,/client_contact_consented_at,provider_contact_consented_at/)
  assert.match(inbox,/request\.status==='agreement_confirmed'/)
  assert.match(inbox,/client_contact_consented_at/)
  assert.match(inbox,/provider_contact_consented_at/)
  assert.match(inbox,/Estado de autorizaciones de contacto/)
})

test('autoriza y revoca exclusivamente mediante la RPC protegida',()=>{
  assert.match(consentFlow,/supabase\.rpc\('set_direct_request_contact_consent',\{p_request_id:request\.id,p_consent:consent\}\)/)
  assert.match(consentFlow,/request\.status!=='agreement_confirmed'/)
  assert.match(consentFlow,/directContactBusyId/)
  assert.doesNotMatch(consentFlow,/\.from\('direct_service_requests'\)\.(?:insert|update|delete)/)
})

test('obtiene el contacto solo por RPC y nunca lee private_contacts',()=>{
  assert.match(consentFlow,/supabase\.rpc\('get_direct_request_shared_contact',\{p_request_id:request\.id\}\)/)
  assert.match(consentFlow,/request\.client_contact_consented_at&&request\.provider_contact_consented_at/)
  assert.doesNotMatch(consentFlow,/\.from\('private_contacts'\)/)
})

test('el teléfono revelado vive solo en memoria y se elimina al perder contexto o autorización',()=>{
  assert.match(app,/const \[directSharedContact,setDirectSharedContact\]=useState<DirectSharedContact\|null>\(null\)/)
  assert.match(app,/if\(screen!=='trabajos'\)\{setDirectSharedContact\(null\)/)
  assert.match(app,/directContactActorRef\.current=userId\s+setDirectSharedContact\(null\)/)
  assert.match(consentFlow,/if\(directContactActorRef\.current!==actorId\)return/)
  assert.match(app,/!request\.client_contact_consented_at\|\|!request\.provider_contact_consented_at\)setDirectSharedContact\(null\)/)
  assert.match(consentFlow,/if\(!consent&&directSharedContact\?\.requestId===request\.id\)setDirectSharedContact\(null\)/)
  assert.doesNotMatch(app,/localStorage\.(?:setItem|getItem)\([^\n]*directSharedContact/)
  assert.doesNotMatch(app,/console\.(?:log|info|debug|error)\([^\n]*(?:directSharedContact|\.phone)/)
})

test('la interfaz evita doble clic y no muestra teléfonos antes del consentimiento bilateral',()=>{
  assert.match(inbox,/disabled=\{contactBusy\}/)
  assert.match(inbox,/bothConsented\?<button/)
  assert.match(inbox,/El teléfono seguirá oculto hasta que ambas partes autoricen compartirlo/)
  assert.match(inbox,/revealed&&<div className="contact-panel"/)
})
