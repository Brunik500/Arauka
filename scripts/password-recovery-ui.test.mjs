import assert from 'node:assert/strict'
import test from 'node:test'
import {readFile} from 'node:fs/promises'

const app=await readFile(new URL('../src/App.tsx',import.meta.url),'utf8')
const helper=await readFile(new URL('../src/lib/passwordRecovery.ts',import.meta.url),'utf8')

test('solicita recuperación con retorno seguro y respuesta no enumerativa',()=>{
  assert.match(app,/¿Olvidaste tu contraseña\?/)
  assert.match(app,/resetPasswordForEmail\(email,\{redirectTo\}\)/)
  assert.match(app,/Si existe una cuenta asociada a ese correo/)
  assert.doesNotMatch(app,/No existe una cuenta asociada/)
})

test('solo PASSWORD_RECOVERY habilita el cambio y updateUser exige sesión',()=>{
  assert.match(app,/event==='PASSWORD_RECOVERY'&&session/)
  assert.match(app,/recoveryStatus!=='ready'/)
  assert.match(app,/auth\.getSession\(\)/)
  assert.match(app,/auth\.updateUser\(\s*\{\s*password\s*:\s*recoveryPassword\s*\}\s*\)/)
  assert.match(app,/await supabase\.auth\.signOut\(\)/)
  assert.match(app,/auth\.signOut\(\{scope:'local'\}\)/)
})

test('el retorno evita el hash de rutas y no persiste secretos',()=>{
  assert.match(helper,/url\.hash=''/)
  assert.match(helper,/LOCAL_PORTS=new Set\(\['5173','5174'\]\)/)
  assert.doesNotMatch(app,/localStorage\.setItem\([^\n]*(recovery|password|token)/i)
  assert.doesNotMatch(app,/console\.(?:log|warn)\([^\n]*(recoveryPassword|recoveryConfirmation)/)
})

test('enlaces inválidos o usados se presentan sin errores técnicos',()=>{
  assert.match(app,/El enlace ya no es válido/)
  assert.match(app,/Puede haber vencido, haber sido utilizado anteriormente o estar incompleto/)
  assert.match(app,/Solicitar otro enlace/)
})
