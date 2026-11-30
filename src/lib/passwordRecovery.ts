const RECOVERY_PARAMETER='arauka_password_recovery'
const LOCAL_HOSTS=new Set(['localhost','127.0.0.1'])
const LOCAL_PORTS=new Set(['5173','5174'])

export function passwordRecoveryRedirect(currentUrl:string){
  const url=new URL(currentUrl)
  const secureRemote=url.protocol==='https:'
  const allowedLocal=url.protocol==='http:'&&LOCAL_HOSTS.has(url.hostname)&&LOCAL_PORTS.has(url.port)
  if(!secureRemote&&!allowedLocal)throw new Error('Origen de recuperación no autorizado')
  url.searchParams.set(RECOVERY_PARAMETER,'1')
  url.hash=''
  return url.toString()
}

export function isPasswordRecoveryReturn(currentUrl:string){
  try{return new URL(currentUrl).searchParams.get(RECOVERY_PARAMETER)==='1'}catch{return false}
}

export function clearPasswordRecoveryMarker(currentUrl:string){
  const url=new URL(currentUrl)
  url.searchParams.delete(RECOVERY_PARAMETER)
  url.hash=''
  return `${url.pathname}${url.search}`
}

export function validateNewPassword(password:string,confirmation:string){
  if(password.length<8)return 'La contraseña debe tener al menos 8 caracteres'
  if(password!==confirmation)return 'Las contraseñas no coinciden'
  return null
}
