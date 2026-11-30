export type CategoryOption={value:string;label:string;key:string}

export function categoryKey(value:string){
  return value.trim().normalize('NFKC').toLocaleLowerCase('es-CL')
}

export function categoryLabel(value:string){
  const normalized=value.trim().normalize('NFC').toLocaleLowerCase('es-CL')
  const [first='',...rest]=Array.from(normalized)
  return first.toLocaleUpperCase('es-CL')+rest.join('')
}

export function categoriesEquivalent(left:string,right:string){
  return categoryKey(left)===categoryKey(right)
}

export function categoryOptions(values:readonly string[]):CategoryOption[]{
  const unique=new Map<string,CategoryOption>()
  for(const value of values){
    const key=categoryKey(value)
    if(key&&!unique.has(key))unique.set(key,{value,label:categoryLabel(value),key})
  }
  const collator=new Intl.Collator('es-CL',{sensitivity:'base'})
  return [...unique.values()].sort((left,right)=>{
    if(left.key==='otros')return right.key==='otros'?0:1
    if(right.key==='otros')return -1
    return collator.compare(left.label,right.label)
  })
}
