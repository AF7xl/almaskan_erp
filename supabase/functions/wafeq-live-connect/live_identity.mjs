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

// Application-side defense in depth. A user-scoped adapter is not a DB role:
// keep database workflow grants locked until transactional authorization is ready.
// Flags have no arguments. Every other call must bind the current company;
// only outcome-recording calls intentionally omit the user argument.
const rpcPolicy=Object.freeze({
 credit:Object.freeze({
  erp_live_credit_draft_enabled:"flag",erp_live_credit_issue_enabled:"flag",
  erp_live_submission_release_enabled:"flag",erp_live_credit_posting_enabled:"flag",
  erp_prepare_live_credit_draft:"user",erp_abandon_live_credit_draft:"user",
  erp_post_einvoice_credit:"user",erp_credit_review_current:"user",
  erp_credit_reserve_number:"user",erp_credit_load_candidate:"user",
  erp_credit_store_validation:"user",erp_credit_claim:"user",erp_credit_mark_uncertain:"outcome"
 }),
 supplier:Object.freeze({
  erp_incoming_accounting_access:"user",erp_list_supplier_payables:"user",
  erp_review_incoming_vat:"user",erp_post_incoming_expense:"user",
  erp_record_supplier_payment:"user",erp_reverse_supplier_payment:"user"
 }),
 inbound:Object.freeze({
  erp_incoming_load_grant:"user",erp_incoming_ingest_xml:"user"
 }),
 outgoing:Object.freeze({
  erp_live_submission_release_enabled:"flag",erp_live_load_workflow_record:"user",
  erp_live_store_validation:"user",erp_live_confirm_and_reserve:"user",
  erp_live_claim_submission:"user",erp_live_independent_gate:"user",
  erp_live_finish_submission:"outcome"
 })
});
export function allowedScopedRpc(group,name,args,company,user){
 if(typeof group!=="string"||typeof name!=="string"||!Object.hasOwn(rpcPolicy,group)||
    !Object.hasOwn(rpcPolicy[group],name)||!Number.isSafeInteger(company)||company<=0||company>2147483647||
    typeof user!=="string"||! /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(user)||
    !args||typeof args!=="object"||Array.isArray(args)||Object.getPrototypeOf(args)!==Object.prototype)return false;
 const rule=rpcPolicy[group][name];
 if(rule==="flag")return Object.keys(args).length===0;
 if(!Object.hasOwn(args,"p_company")||args.p_company!==company)return false;
 if(rule==="user")return Object.hasOwn(args,"p_user")&&args.p_user===user;
 return rule==="outcome"&&!Object.hasOwn(args,"p_user");
}

// Never buffer an unbounded provider response. Count bytes, not UTF-16 characters.
// Invalid, oversized or truncated JSON is an uncertain result, never acceptance.
export async function boundedProviderJson(response,max=262144){
 if(!Number.isSafeInteger(max)||max<=0||max>262144)throw Error("Invalid response limit");
 const length=response.headers.get("content-length");
 if(!response.body||(length!==null&&(!/^\d+$/.test(length)||Number(length)>max))){
   await response.body?.cancel();throw Error("Provider response unavailable");
 }
 const reader=response.body.getReader(),chunks=[];let total=0;
 try{
   while(true){
     const {done,value}=await reader.read();if(done)break;
     if(!(value instanceof Uint8Array)||value.byteLength>max-total){await reader.cancel();throw Error("Provider response exceeds limit");}
     total+=value.byteLength;chunks.push(value);
   }
 }finally{reader.releaseLock();}
 const data=new Uint8Array(total);let offset=0;
 for(const chunk of chunks){data.set(chunk,offset);offset+=chunk.byteLength;}
 return JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(data));
}
