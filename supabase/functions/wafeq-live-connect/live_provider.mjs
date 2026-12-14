// Release candidate only. Not imported by the deployed read-only function.
// A separately authorized write grant and independently evaluated release
// gate are required. Never omit the taxpayer or grant headers.
import {bodyHash,originalKey} from "./live_submission_machine.mjs";
import {validLiveKey} from "./live_identity.mjs";
const root="https://api.wafeq.com/ae/v1";
const obj=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
const hash=v=>typeof v==="string"&&/^[0-9a-f]{64}$/.test(v);
const docId=v=>typeof v==="string"&&/^inv_[A-Za-z0-9_-]{1,100}$/.test(v);
const positive=(v)=>Number.isSafeInteger(v)&&v>0;
const date=v=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
function fils(v){
 if(typeof v!=="number"&&typeof v!=="string")return null;
 const s=String(v);if(!/^\d{1,10}(?:\.\d{1,2})?$/.test(s))return null;
 const [w,f=""]=s.split(".");return Number(w)*100+Number(f.padEnd(2,"0"));
}
export function authorizedWriteGrant(g,record){
 const scopes=g?.scopes;
 return !!g&&g.active===true&&g.environment==="live"&&g.company_id===record.company_id&&g.connection_attempt_id===record.connection_attempt_id&&g.taxpayer_id===record.taxpayer_id&&g.grant_id===record.grant_id&&Array.isArray(scopes)&&scopes.length===3&&new Set(scopes).size===3&&["invoices:read","invoices:write","taxpayer:read"].every(x=>scopes.includes(x));
}
// Initial release supports only our existing one-line standard-rate charge,
// not arbitrary uploaded JSON or special transaction types.
export async function inspectPayload(record){
 if(!uuid(record?.invoice_id)||!uuid(record?.connection_attempt_id)||!positive(record?.company_id)||!hash(record?.payload_sha256)||typeof record.payload!=="string"||new TextEncoder().encode(record.payload).length>262144||await bodyHash(record.payload)!==record.payload_sha256)return null;
 let p;try{p=obj(JSON.parse(record.payload));}catch{return null;}
 const buyer=obj(p?.customer),lines=p?.line_items;
 if(!p||Object.keys(p).some(k=>!["invoice_number","source_id","issue_date","due_date","currency","customer","line_items","preceding_invoices"].includes(k))||p.source_id!==record.invoice_id||typeof p.invoice_number!=="string"||!p.invoice_number.trim()||p.invoice_number.length>64||p.currency!=="AED"||!date(p.issue_date)||!date(p.due_date)||p.due_date<p.issue_date||!buyer||!/^1[0-9]{12}03$/.test(buyer.vat_number??"")||buyer.id!=="0235:"+buyer.vat_number.slice(0,10)||!Array.isArray(lines)||lines.length!==1)return null;
 const l=obj(lines[0]);if(!l||Object.keys(l).some(k=>!["description","quantity","unit_code","unit_price","tax_category","tax_percent"].includes(k))||l.quantity!==1||l.unit_code!=="E48"||l.tax_category!=="S"||l.tax_percent!==5||typeof l.description!=="string"||!l.description.trim())return null;
 const net=fils(l.unit_price);if(!positive(net))return null;
 const vat=Number((BigInt(net)*5n+50n)/100n),total=net+vat;
 if(net!==record.net_fils||vat!==record.vat_fils||total!==record.total_fils)return null;
 return {invoice_number:p.invoice_number,source_id:p.source_id,recipient:buyer.id,total_fils:total};
}
export function validationResult(http,raw,expected){
 const r=obj(raw);
 if(http!==200||!r)return {status:"unavailable"};
 if(r.valid===false)return {status:"blocked",reason:"provider_validation_failed"};
 if(!expected||r.valid!==true||r.invoice_id!==expected.invoice_number||r.invoice_type_code!=="380"||r.profile_execution_id!=="00000000"||r.effective_recipient_id!==expected.recipient||r.route!=="delivery"||!Array.isArray(r.errors)||r.errors.length!==0||!Array.isArray(r.warnings)||r.warnings.length!==0)return {status:"blocked",reason:"validation_scope_or_identity_unconfirmed"};
 return {status:"validated",response:{valid:true,invoice_id:r.invoice_id,invoice_type_code:"380",profile_execution_id:"00000000",effective_recipient_id:r.effective_recipient_id,route:"delivery",errors:[],warnings:[]}};
}
export function matchProviderDocument(raw,expected,documentId){
 const outer=obj(raw),d=obj(outer?.document)??obj(outer?.invoice)??obj(outer?.data)??outer;
 if(!d||!expected||!docId(documentId))return false;
 const ids=[d.document_id,d.id,d.invoice_id].filter(v=>typeof v==="string"&&v.startsWith("inv_"));
 return ids.includes(documentId)&&ids.every(v=>v===documentId)&&(d.document_id==null||d.document_id===documentId)&&d.source_id===expected.source_id&&d.invoice_number===expected.invoice_number&&d.currency==="AED"&&fils(d.total)===expected.total_fils&&d.invoice_type_code==="380"&&d.recipient_id===expected.recipient;
}
export function createLiveProvider({key,fetcher=fetch,resolveGrant,releaseGate}){
 if(!validLiveKey(key)||typeof resolveGrant!=="function"||typeof releaseGate!=="function")throw Error("Live provider not configured");
 async function request(record,path,method,body,idem){
   if(await releaseGate(record)!==true||!authorizedWriteGrant(await resolveGrant(record),record)||!/^txpay_[A-Za-z0-9_-]{1,100}$/.test(record.taxpayer_id??"")||!/^tgr_[A-Za-z0-9_-]{1,100}$/.test(record.grant_id??""))return {http:0,body:null};
   const headers={Authorization:"Api-Key "+key,"x-ae-taxpayer-id":record.taxpayer_id,"x-ae-grant-id":record.grant_id,Accept:"application/json",...(body===undefined?{}:{"Content-Type":"application/json"}),...(idem?{"Idempotency-Key":idem}:{}),...(method==="POST"&&path==="/invoices"?{Prefer:"respond-async"}:{})};
   try{
     const r=await fetcher(root+path,{method,headers,redirect:"error",signal:AbortSignal.timeout(15000),...(body===undefined?{}:{body})});
     if(![200,202].includes(r.status)){await r.body?.cancel();return {http:r.status,body:null};}
     const raw=await r.text();if(raw.length>262144)return {http:0,body:null};
     return {http:r.status,body:JSON.parse(raw)};
   }catch{return {http:0,body:null};}
 }
 return {
   async validate(record){
     const expected=await inspectPayload(record);if(!expected)return {status:"blocked",reason:"payload_mismatch"};
     const r=await request(record,"/invoices/validate","POST",record.payload);
     return validationResult(r.http,r.body,expected);
   },
   // A send must use an already claimed reservation and exact approved bytes.
   async submit(record){
     if(record?.status!=="submitting"||!await inspectPayload(record)||record.idempotency_key!==originalKey(record.invoice_id,record.payload_sha256))return {http:0,body:null};
     return request(record,"/invoices","POST",record.payload,record.idempotency_key);
   },
   async receipt(record){
     if(!["submitting","uncertain"].includes(record?.status)||!await inspectPayload(record)||record.idempotency_key!==originalKey(record.invoice_id,record.payload_sha256))return {http:0,body:null};
     return request(record,"/submissions/receipt","GET",undefined,record.idempotency_key);
   },
   async document(record,id){
     if(!docId(id)||!await inspectPayload(record))return {http:0,body:null};
     return request(record,"/invoices/"+encodeURIComponent(id),"GET");
   }
 };
}
