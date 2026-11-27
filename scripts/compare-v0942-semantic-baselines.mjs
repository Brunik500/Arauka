import {readFile} from 'node:fs/promises'
import path from 'node:path'
import {fileURLToPath,pathToFileURL} from 'node:url'

const REQUIRED_COLUMNS=['check_name','expected','observed','matches','blocker']

export function parseCsv(text){
  const rows=[]
  let row=[]
  let field=''
  let quoted=false
  const input=text.replace(/^\uFEFF/,'')
  for(let i=0;i<input.length;i+=1){
    const char=input[i]
    if(quoted){
      if(char==='"' && input[i+1]==='"'){field+='"';i+=1}
      else if(char==='"')quoted=false
      else field+=char
      continue
    }
    if(char==='"'){quoted=true;continue}
    if(char===','){row.push(field);field='';continue}
    if(char==='\n'){
      row.push(field.replace(/\r$/,''));field=''
      if(row.some(value=>value!==''))rows.push(row)
      row=[]
      continue
    }
    field+=char
  }
  if(quoted)throw new Error('CSV invalido: comillas sin cerrar')
  if(field!==''||row.length){row.push(field.replace(/\r$/,''));rows.push(row)}
  if(rows.length===0)throw new Error('CSV vacio')
  const headers=rows[0]
  for(const column of REQUIRED_COLUMNS)if(!headers.includes(column))throw new Error(`Falta columna CSV: ${column}`)
  return rows.slice(1).map((values,index)=>{
    if(values.length!==headers.length)throw new Error(`CSV invalido en fila ${index+2}`)
    return Object.fromEntries(headers.map((header,column)=>[header,values[column]]))
  })
}

const bool=value=>value.trim().toLowerCase()==='true'
const nullish=value=>value.trim()===''||value.trim().toLowerCase()==='null'

export function compareSemanticBaselines(baselineRows,postflightRows){
  const baseline=baselineRows.filter(row=>row.check_name.startsWith('baseline '))
  const postflight=postflightRows.filter(row=>row.check_name.startsWith('baseline '))
  const baselineMap=new Map(baseline.map(row=>[row.check_name,row]))
  const postflightMap=new Map(postflight.map(row=>[row.check_name,row]))
  const duplicateBaseline=baseline.length!==baselineMap.size
  const duplicatePostflight=postflight.length!==postflightMap.size
  const missing=[...baselineMap.keys()].filter(name=>!postflightMap.has(name))
  const extra=[...postflightMap.keys()].filter(name=>!baselineMap.has(name))
  const different=[...baselineMap.keys()].filter(name=>postflightMap.has(name)&&baselineMap.get(name).observed!==postflightMap.get(name).observed)
  const baselineIncorrectlyApproved=postflight.filter(row=>!nullish(row.matches)).map(row=>row.check_name)
  const failedBlockers=postflightRows
    .filter(row=>bool(row.blocker)&&row.check_name!=='RESUMEN'&&!bool(row.matches))
    .map(row=>row.check_name)
  const summary=postflightRows.find(row=>row.check_name==='RESUMEN')
  const summaryFailed=!summary||!bool(summary.matches)
  const ok=baseline.length>0&&!duplicateBaseline&&!duplicatePostflight&&!missing.length&&!extra.length&&
    !different.length&&!baselineIncorrectlyApproved.length&&!failedBlockers.length&&!summaryFailed
  return {ok,baselineCount:baseline.length,duplicateBaseline,duplicatePostflight,missing,extra,different,
    baselineIncorrectlyApproved,failedBlockers,summaryFailed}
}

function printNames(label,names){
  if(names.length)process.stderr.write(`${label}: ${names.join(', ')}\n`)
}

async function main(){
  const [baselinePath,postflightPath]=process.argv.slice(2)
  if(!baselinePath||!postflightPath){
    process.stderr.write('Uso: node scripts/compare-v0942-semantic-baselines.mjs <preflight.csv> <postflight.csv>\n')
    process.exitCode=2
    return
  }
  const [baselineText,postflightText]=await Promise.all([readFile(baselinePath,'utf8'),readFile(postflightPath,'utf8')])
  const result=compareSemanticBaselines(parseCsv(baselineText),parseCsv(postflightText))
  if(result.ok){
    process.stdout.write(`PASS: ${result.baselineCount} huellas coinciden y todos los controles bloqueantes aprobaron.\n`)
    return
  }
  process.stderr.write('BLOCKED: la comparacion v0.9.4.2 no aprobo.\n')
  if(result.duplicateBaseline)process.stderr.write('El preflight contiene nombres baseline duplicados.\n')
  if(result.duplicatePostflight)process.stderr.write('El postflight contiene nombres baseline duplicados.\n')
  printNames('Faltan en postflight',result.missing)
  printNames('Sobran en postflight',result.extra)
  printNames('Contenido diferente',result.different)
  printNames('Huellas marcadas indebidamente como aprobadas',result.baselineIncorrectlyApproved)
  printNames('Controles bloqueantes fallidos',result.failedBlockers)
  if(result.summaryFailed)process.stderr.write('RESUMEN postflight ausente o fallido.\n')
  process.exitCode=1
}

const invoked=process.argv[1]&&pathToFileURL(path.resolve(process.argv[1])).href===import.meta.url
if(invoked)main().catch(error=>{
  process.stderr.write(`BLOCKED: ${error instanceof Error?error.message:'error desconocido'}\n`)
  process.exitCode=1
})
