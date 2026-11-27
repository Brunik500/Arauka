import assert from 'node:assert/strict'
import test from 'node:test'
import {compareSemanticBaselines,parseCsv} from './compare-v0942-semantic-baselines.mjs'

const header='check_name,expected,observed,matches,blocker\r\n'
const baseline=header+
  'baseline funcion public.demo(),registrar,"signature=demo(); md5=abc",,false\r\n'+
  'RESUMEN,resumen,ok,true,true\r\n'
const postflight=header+
  'baseline funcion public.demo(),comparar,"signature=demo(); md5=abc",,false\r\n'+
  'control,expected,observed,true,true\r\n'+
  'RESUMEN,resumen,ok,true,true\r\n'

test('parser CSV conserva campos citados y saltos CRLF',()=>{
  const rows=parseCsv(postflight)
  assert.equal(rows[0].observed,'signature=demo(); md5=abc')
  assert.equal(rows.length,3)
})

test('comparador aprueba huellas iguales sin imprimir su contenido',()=>{
  const result=compareSemanticBaselines(parseCsv(baseline),parseCsv(postflight))
  assert.equal(result.ok,true)
  assert.equal(result.baselineCount,1)
})

test('comparador reconoce el texto null exportado por Supabase como baseline pendiente',()=>{
  const exportedBaseline=baseline.replace('md5=abc",,false','md5=abc",null,false')
  const exportedPostflight=postflight.replace('md5=abc",,false','md5=abc",null,false')
  assert.equal(compareSemanticBaselines(parseCsv(exportedBaseline),parseCsv(exportedPostflight)).ok,true)
})

test('comparador bloquea diferencias, faltantes y controles fallidos',()=>{
  const changed=postflight.replace('md5=abc','md5=def').replace('control,expected,observed,true,true','control,expected,observed,false,true')
  const result=compareSemanticBaselines(parseCsv(baseline),parseCsv(changed))
  assert.equal(result.ok,false)
  assert.deepEqual(result.different,['baseline funcion public.demo()'])
  assert.deepEqual(result.failedBlockers,['control'])
})

test('comparador bloquea una huella marcada como aprobada dentro del SQL',()=>{
  const incorrectlyApproved=postflight.replace('md5=abc",,false','md5=abc",true,false')
  const result=compareSemanticBaselines(parseCsv(baseline),parseCsv(incorrectlyApproved))
  assert.equal(result.ok,false)
  assert.deepEqual(result.baselineIncorrectlyApproved,['baseline funcion public.demo()'])
})
