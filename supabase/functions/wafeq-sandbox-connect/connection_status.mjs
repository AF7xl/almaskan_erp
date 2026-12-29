// Never equate a stored OAuth grant with verified access.
export function reconnectAllowed(access){
  return access?.api_status==="rejected"&&access.http_status===403&&access.grant_revoked===true;
}
export function providerAccess(http){
  if(http===200)return "verified";
  if([401,403,404].includes(http))return "rejected";
  return "unavailable";
}
