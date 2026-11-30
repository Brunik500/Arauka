import assert from 'node:assert/strict'
import test from 'node:test'
import {categoriesEquivalent,categoryLabel,categoryOptions} from './categories.ts'

test('ordena categorías con es-CL y mantiene Otros al final',()=>{
  assert.deepEqual(categoryOptions(['otros','Pintura','áridos','Albañilería']).map(item=>item.label),['Albañilería','Áridos','Pintura','Otros'])
})

test('deduplica ignorando mayúsculas y Unicode equivalente',()=>{
  const decomposed='gasfiteri\u0301a'
  const options=categoryOptions([decomposed,'GASFITERÍA','gasfitería','Electricidad'])
  assert.deepEqual(options.map(item=>item.label),['Electricidad','Gasfitería'])
  assert.equal(options.find(item=>item.key==='gasfitería')?.value,decomposed)
})

test('presenta la primera letra en mayúscula',()=>{
  assert.equal(categoryLabel('  cARPINTERÍA '),'Carpintería')
  assert.equal(categoryLabel('áRIDOS'),'Áridos')
})

test('compara valores históricos sin reescribirlos',()=>{
  assert.equal(categoriesEquivalent('Construccio\u0301n','CONSTRUCCIÓN'),true)
  const historical='eLECTRICIDAD'
  assert.equal(categoryOptions([historical,'Electricidad'])[0].value,historical)
})
