// Never equate a stored OAuth grant with verified access.
export function reconnectAllowed(access){
  return access?.api_status==="rejected"&&[403,404].includes(access.http_status);
}
export function providerAccess(http){
  if(http===200)return "verified";
  if([401,403,404].includes(http))return "rejected";
  return "unavailable";
}
