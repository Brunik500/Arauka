export type ChileanPhoneKind='mobile'|'landline'
export type ChileanPhoneResult=
  |{valid:true;normalized:string;kind:ChileanPhoneKind}
  |{valid:false;normalized:null;kind:null}

export function parseChileanPhone(value:string):ChileanPhoneResult{
  const presented=value.trim()
  if(!presented||!/^[+0-9 ]+$/.test(presented))return {valid:false,normalized:null,kind:null}
  const compact=presented.replace(/ /g,'')
  if(!/^\+56\d{9}$/.test(compact)||compact.startsWith('+5656'))return {valid:false,normalized:null,kind:null}
  const national=compact.slice(3)
  if(/^9\d{8}$/.test(national))return {valid:true,normalized:compact,kind:'mobile'}
  if(/^[2-7]\d{8}$/.test(national))return {valid:true,normalized:compact,kind:'landline'}
  return {valid:false,normalized:null,kind:null}
}
