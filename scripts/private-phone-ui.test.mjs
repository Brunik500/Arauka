import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'
import test from 'node:test'

const app=await readFile(new URL('../src/App.tsx',import.meta.url),'utf8')
const saveFlow=app.slice(app.indexOf('async function savePhone'),app.indexOf('async function uploadPortfolio'))

test('el formulario privado usa el helper y guarda exclusivamente el valor normalizado',()=>{
  assert.match(saveFlow,/const parsed=parseChileanPhone\(myPhone\)/)
  assert.match(saveFlow,/phone:parsed\.normalized/)
  assert.doesNotMatch(saveFlow,/phone:myPhone/)
})

test('un formato inválido muestra un mensaje y detiene el guardado',()=>{
  assert.match(saveFlow,/if\(!parsed\.valid\)\{setPhoneError\('Ingresa un teléfono chileno válido:/)
  assert.match(app,/phoneError&&<p className="form-error" role="alert">/)
})

test('la corrección no modifica las RPC de consentimiento bilateral',()=>{
  assert.match(app,/rpc\('set_direct_request_contact_consent'/)
  assert.match(app,/rpc\('get_direct_request_shared_contact'/)
  assert.doesNotMatch(saveFlow,/directContact|contact_consent|get_direct_request_shared_contact/)
})
