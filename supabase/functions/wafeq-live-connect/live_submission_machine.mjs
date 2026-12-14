// Unwired release candidate. The current runtime has no journal write grants,
// no live-write OAuth grant and no route that invokes these functions.
// All storage and provider operations are injected; tests use fictional data.
const uuid=v=>typeof v==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/.test(v);
const hash=v=>typeof v==="string"&&/^[a-f0-9]{64}$/.test(v);
const docId=v=>typeof v==="string"&&/^inv_[A-Za-z0-9_-]{1,100}$/.test(v);
const object=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
export async function bodyHash(body){
 if(typeof body!=="string")throw Error("Invalid body");
 return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(body))),x=>x.toString(16).padStart(2,"0")).join("");
}
export function originalKey(invoiceId,sha){
 if(!uuid(invoiceId)||!hash(sha))throw Error("Invalid original identity");
 return "erp-live-"+invoiceId+"-"+sha;
}
export function acceptance(http,raw){
 const r=object(raw);
 if(!r||r.success===false||!docId(r.document_id))return null;
 if(!(http===202&&["queued","reporting_only"].includes(r.status)||http===200&&["delivered","failed"].includes(r.status)))return null;
 return {document_id:r.document_id,submission_status:r.status};
}
const terminal=(status,extra={})=>({status,...extra});
const immutable=["id","company_id","invoice_id","draft_id","source_version","evidence_sha256","payload","payload_sha256","idempotency_key","connection_attempt_id","taxpayer_id","grant_id","approved_by","approved_at","validated_at"];
const same=(a,b)=>!!a&&!!b&&immutable.every(k=>a[k]===b[k]);
async function reservationValid(r){
 if(!r||!uuid(r.id)||!uuid(r.invoice_id)||!uuid(r.draft_id)||!uuid(r.connection_attempt_id)||!uuid(r.approved_by)||!Number.isSafeInteger(r.company_id)||r.company_id<=0||!Number.isSafeInteger(r.source_version)||r.source_version<=0||!hash(r.evidence_sha256)||!hash(r.payload_sha256)||typeof r.payload!=="string"||new TextEncoder().encode(r.payload).length>262144||!/^txpay_[A-Za-z0-9_-]{1,100}$/.test(r.taxpayer_id??"")||!/^tgr_[A-Za-z0-9_-]{1,100}$/.test(r.grant_id??"")||r.idempotency_key!==originalKey(r.invoice_id,r.payload_sha256))return false;
 const v=Date.parse(r.validated_at),a=Date.parse(r.approved_at);
 if(!Number.isFinite(v)||!Number.isFinite(a)||a<v||await bodyHash(r.payload)!==r.payload_sha256)return false;
 try{const p=object(JSON.parse(r.payload));return !!p&&p.source_id===r.invoice_id&&p.currency==="AED"&&typeof p.invoice_number==="string"&&p.invoice_number.length>0&&p.invoice_number.length<=64;}catch{return false;}
}
// Required integration contract: gate must independently check release, fresh
// explicit approval, ASP validation of these exact bytes, live write grant,
// source version, parties and history. claim must be an atomic reserved->submitting CAS.
export async function submitReserved(record,{gate,claim,send,finish}){
 if(record?.status!=="reserved"||!await reservationValid(record))return terminal("blocked");
 if(await gate(record)!==true)return terminal("blocked");
 const claimed=await claim(record);
 if(!same(record,claimed)||claimed.status!=="submitting")return terminal("not_claimed");
 // After claim, never return to reserved. Unknown outcomes are recovery-only.
 try{
   if(await gate(claimed)!==true){
     await finish(claimed,{status:"uncertain"});
     return terminal("uncertain");
   }
   const response=await send({body:claimed.payload,key:claimed.idempotency_key,taxpayer_id:claimed.taxpayer_id,grant_id:claimed.grant_id});
   const parsed=acceptance(response?.http,response?.body);
   if(!parsed){await finish(claimed,{status:"uncertain"});return terminal("uncertain");}
   const saved=await finish(claimed,{status:"accepted",...parsed});
   return saved===true?terminal("accepted",parsed):terminal("uncertain");
 }catch{
   try{await finish(claimed,{status:"uncertain"});}catch{/* durable claim remains; no resend */}
   return terminal("uncertain");
 }
}
// Unknown receipts or contradictory identity never authorize a new key.
// Recovery performs only read operations, and must independently reconcile the
// exact original amount and identity before accepting the receipt.
export async function recoverReserved(record,{gate,receipt,document,match,finish}){
 if(!["submitting","uncertain"].includes(record?.status)||!await reservationValid(record))return terminal("blocked");
 try{
   if(await gate(record)!==true)return terminal("blocked");
   const response=await receipt(record.idempotency_key,record);
   const parsed=acceptance(response?.http,response?.body);
   if(!parsed)return terminal("uncertain");
   const detail=await document(parsed.document_id,record);
   if(await match(detail,record,parsed.document_id)!==true||await gate(record)!==true)return terminal("uncertain");
   return await finish(record,{status:"accepted",...parsed})===true?terminal("accepted",parsed):terminal("uncertain");
 }catch{return terminal("uncertain");}
}
