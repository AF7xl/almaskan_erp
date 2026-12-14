// Live scopes are explicit. Inbound uses a separate grant; no sandbox credentials.
export const liveScopes=["invoices:read","taxpayer:read"];
export const outgoingScopes=["invoices:read","invoices:write","taxpayer:read"];
export const incomingScopes=["inbound:read","invoices:read","taxpayer:read"];
export function scopesForMode(mode){return mode==="read_only"?[...liveScopes]:mode==="outgoing"?[...outgoingScopes]:mode==="incoming"?[...incomingScopes]:[];}
export const validLiveKey=v=>typeof v==="string"&&/^pk_live_[A-Za-z0-9_-]+$/.test(v);
export function expectedTin(profile,company){
  const tin=profile?.tin,trn=company?.trn;
  return typeof tin==="string"&&/^1[0-9]{9}$/.test(tin)&&typeof trn==="string"&&/^1[0-9]{12}03$/.test(trn)&&trn.slice(0,10)===tin?tin:null;
}
export function readLiveAuthorization(token,attempt){
  if(!token||typeof token!=="object"||!attempt||typeof token.access_token!=="string"||!/^wat_live_[A-Za-z0-9_-]+$/.test(token.access_token)||token.external_id!==attempt.external_id||String(token.tin)!==attempt.expected_tin||!/^txpay_[A-Za-z0-9_-]{1,100}$/.test(String(token.taxpayer_id??""))||!/^tgr_[A-Za-z0-9_-]{1,100}$/.test(String(token.grant_id??"")))return null;
  const scopes=typeof token.scope==="string"?[...new Set(token.scope.trim().split(/\s+/).filter(Boolean))]:[];
  const expected=scopesForMode(attempt.requested_mode??"read_only");
  if(!expected.length||scopes.length!==expected.length||!expected.every(s=>scopes.includes(s)))return null;
  return {taxpayer_id:token.taxpayer_id,grant_id:token.grant_id,tin:String(token.tin)};
}
