// Non-transmitting candidate for linked standard-rated credit notes only.
// Official number allocation, independent credit approval and posting are separate.
// No network call occurs during mapping. Never reuse the original invoice's key.
import {bodyHash} from "./live_submission_machine.mjs";
import {inspectPayload,authorizedWriteGrant} from "./live_provider.mjs";
import {validLiveKey} from "./live_identity.mjs";
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
const day=v=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
const obj=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
const vat=n=>Number((BigInt(n)*5n+50n)/100n);
const supportedReasons=new Set(["DL8.61.1.A","DL8.61.1.C","DL8.61.1.D"]);
export async function buildCreditCandidate(plan,original,review){
 const fail=reason=>({status:"blocked",reason,send_enabled:false});
 const identity=await inspectPayload(original);
 if(!identity||original.status!=="accepted"||!uuid(plan?.id)||plan.status!=="planned_locally"||plan.company_id!==original.company_id||plan.original_submission_id!==original.id||plan.original_invoice_id!==original.invoice_id||plan.original_document_id!==original.document_id||plan.original_evidence_sha256!==original.evidence_sha256||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(original.document_id??"")||plan.original_invoice_number!==identity.invoice_number)return fail("original_mismatch");
 const p=JSON.parse(original.payload);
 if(!review||review.independent_review!==true||review.original_delivery_status!=="delivered_confirmed"||review.original_reporting_status!=="reported"||review.number_reserved!==true||typeof review.credit_note_number!=="string"||!/^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/.test(review.credit_note_number)||review.credit_note_number===p.invoice_number||!day(review.issue_date)||!day(p.issue_date)||review.issue_date<p.issue_date||plan.original_issue_date!==p.issue_date||!supportedReasons.has(review.reason_code))return fail("credit_review_required");
 const n=plan.net_fils,v=plan.vat_fils,prior=plan.previous_credit_net_fils,pv=plan.previous_credit_vat_fils;
 if(![n,v,prior,pv,plan.total_fils].every(Number.isSafeInteger)||n<=0||prior<0||prior+n>original.net_fils||plan.original_net_fils!==original.net_fils||plan.original_vat_fils!==original.vat_fils||pv!==vat(prior)||v!==vat(prior+n)-pv||plan.total_fils!==n+v)return fail("credit_amount_mismatch");
 // Wafeq calculates the tax of this individual credit line. Do not send
 // a rounding-difference plan until an explicitly supported adjustment exists.
 if(v!==vat(n))return fail("individual_vat_rounding_review");
 const why=typeof plan.reason==="string"?plan.reason.trim():"";
 if(why.length<8||why.length>800)return fail("reason_required");
 const body={credit_note_number:review.credit_note_number,issue_date:review.issue_date,source_id:plan.id,currency:"AED",previous_invoice_source:"ap",previous_document_id:original.document_id,credit_note_reason_code:review.reason_code,customer:p.customer,line_items:[{description:why,quantity:1,unit_code:"E48",unit_price:n/100,tax_category:"S",tax_percent:5}]};
 const payload=JSON.stringify(body),fingerprint=await bodyHash(payload);
 return {status:"candidate_prepared",send_enabled:false,company_id:plan.company_id,draft_id:plan.id,original_submission_id:original.id,original_document_id:original.document_id,connection_attempt_id:original.connection_attempt_id,taxpayer_id:original.taxpayer_id,grant_id:original.grant_id,net_fils:n,vat_fils:v,total_fils:n+v,recipient:identity.recipient,credit_note_number:review.credit_note_number,payload,payload_sha256:fingerprint,idempotency_key:"erp-credit-"+plan.id+"-"+fingerprint};
}
export function createCreditValidation({key,releaseGate,resolveGrant,fetcher=fetch}){
 if(!validLiveKey(key)||typeof releaseGate!=="function"||typeof resolveGrant!=="function")throw Error("Credit provider not configured");
 return async (candidate,plan,original,review)=>{
  const reject=reason=>({status:"blocked",reason,send_enabled:false});
  try{
   if(await releaseGate()!==true)return reject("credit_release_locked");
   const built=await buildCreditCandidate(plan,original,review);
   if(built.status!=="candidate_prepared"||Object.keys(built).some(k=>built[k]!==candidate?.[k])||!authorizedWriteGrant(await resolveGrant(original),original))return reject("candidate_or_grant_mismatch");
   const r=await fetcher("https://api.wafeq.com/ae/v1/credit-notes/validate",{method:"POST",redirect:"error",signal:AbortSignal.timeout(15000),headers:{Authorization:"Api-Key "+key,"x-ae-taxpayer-id":original.taxpayer_id,"x-ae-grant-id":original.grant_id,Accept:"application/json","Content-Type":"application/json"},body:built.payload});
   if(r.status!==200){await r.body?.cancel();return reject("provider_validation_unavailable");}
   const raw=await r.text();if(raw.length>262144)return reject("provider_validation_unavailable");
   const d=obj(JSON.parse(raw));
   if(!d||d.valid!==true||d.invoice_id!==built.credit_note_number||d.invoice_type_code!=="381"||d.profile_execution_id!=="00000000"||d.effective_recipient_id!==built.recipient||d.route!=="delivery"||!Array.isArray(d.errors)||d.errors.length||!Array.isArray(d.warnings)||d.warnings.length)return reject("credit_validation_unconfirmed");
   return {status:"validated_candidate",payload_sha256:built.payload_sha256,response:{valid:true,invoice_id:d.invoice_id,invoice_type_code:"381",profile_execution_id:"00000000",effective_recipient_id:d.effective_recipient_id,route:"delivery",errors:[],warnings:[]},send_enabled:false};
  }catch{return reject("credit_validation_unavailable");}
 };
}
