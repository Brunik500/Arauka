import assert from 'node:assert/strict'
import test from 'node:test'
import {parseChileanPhone} from './chileanPhone.ts'

test('acepta y normaliza móviles chilenos con espacios de presentación',()=>{
  assert.deepEqual(parseChileanPhone('+56 9 1234 5678'),{valid:true,normalized:'+56912345678',kind:'mobile'})
  assert.deepEqual(parseChileanPhone('  +56987654321  '),{valid:true,normalized:'+56987654321',kind:'mobile'})
})

test('acepta teléfonos fijos chilenos con nueve dígitos nacionales',()=>{
  assert.deepEqual(parseChileanPhone('+56 2 2345 6789'),{valid:true,normalized:'+56223456789',kind:'landline'})
  assert.deepEqual(parseChileanPhone('+56 45 234 5678'),{valid:true,normalized:'+56452345678',kind:'landline'})
})

test('rechaza números cortos, largos y móviles que no comienzan con 9',()=>{
  for(const value of ['+56 9 1234 567','+56 9 1234 56789','+56 8 1234 5678'])assert.equal(parseChileanPhone(value).valid,false)
})

test('rechaza prefijos duplicados y caracteres no admitidos',()=>{
  for(const value of ['+56 56 1234 567','+56 (9) 1234 5678','+56-9-1234-5678','56912345678','+57 9 1234 5678'])assert.equal(parseChileanPhone(value).valid,false)
})
