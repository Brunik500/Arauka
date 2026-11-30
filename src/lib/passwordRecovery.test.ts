import assert from 'node:assert/strict'
import test from 'node:test'
import {clearPasswordRecoveryMarker,isPasswordRecoveryReturn,passwordRecoveryRedirect,validateNewPassword} from './passwordRecovery.ts'

test('crea retornos sin hash para los puertos locales autorizados',()=>{
  for(const port of ['5173','5174']){
    const redirect=passwordRecoveryRedirect(`http://localhost:${port}/app?mode=staging#/cliente/inicio`)
    assert.equal(redirect,`http://localhost:${port}/app?mode=staging&arauka_password_recovery=1`)
    assert.equal(isPasswordRecoveryReturn(redirect),true)
  }
})

test('conserva un origen HTTPS y rechaza orígenes locales inseguros',()=>{
  assert.equal(passwordRecoveryRedirect('https://staging.arauka.cl/#/cliente/inicio'),'https://staging.arauka.cl/?arauka_password_recovery=1')
  assert.throws(()=>passwordRecoveryRedirect('http://localhost:5175/#/cliente/inicio'),/no autorizado/)
  assert.throws(()=>passwordRecoveryRedirect('http://example.com/#/cliente/inicio'),/no autorizado/)
})

test('retira el marcador sin conservar fragmentos ni credenciales',()=>{
  assert.equal(clearPasswordRecoveryMarker('http://localhost:5173/?arauka_password_recovery=1#access_token=secreto'),'/')
})

test('valida longitud y coincidencia antes de actualizar',()=>{
  assert.match(validateNewPassword('corta','corta')??'',/8 caracteres/)
  assert.equal(validateNewPassword('Segura-123','Distinta-123'),'Las contraseñas no coinciden')
  assert.equal(validateNewPassword('Segura-123','Segura-123'),null)
})
