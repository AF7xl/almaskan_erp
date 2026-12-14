import {buildCreditCandidate,createCreditValidation} from "./credit_note_candidate.mjs";
import {authorizedWriteGrant} from "./live_provider.mjs";
import {acceptance} from "./live_submission_machine.mjs";
import {validLiveKey} from "./live_identity.mjs";
const uuid=v=>typeof v==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/.test(v);
const hash=v=>typeof v==="string"&&/^[a-f0-9]{64}$/.test(v);
const blocked=(reason="credit_review_required")=>({status:"blocked",reason,send_enabled:false});
const bound=(r,c)=>!!r&&r.company_id===c.company_id&&r.draft_id===c.draft_id&&r.original_submission_id===c.original_submission_id&&r.connection_attempt_id===c.connection_attempt_id&&r.taxpayer_id===c.taxpayer_id&&r.grant_id===c.grant_id&&r.credit_note_number===c.credit_note_number&&r.payload===c.payload&&r.payload_sha256===c.payload_sha256&&r.idempotency_key===c.idempotency_key;
export function createCreditWorkflow({rpc,key,resolveGrant,verifyFresh,fetcher=fetch}){
 if(!validLiveKey(key)||[rpc,resolveGrant,verifyFresh].some(x=>typeof x!=="function"))throw Error("Credit workflow not configured");
 const released=async()=>await rpc("erp_live_credit_issue_enabled",{})===true&&await rpc("erp_live_submission_release_enabled",{})===true;
 const validation=createCreditValidation({key,releaseGate:released,resolveGrant,fetcher});
 const args=(s,id)=>({p_company:s.company,p_user:s.user,p_draft:id});
 const scoped=(s,id)=>Number.isSafeInteger(s?.company)&&s.company>0&&uuid(s.user)&&uuid(id);
 const load=(s,id)=>rpc("erp_credit_load_candidate",args(s,id));
 const fresh=async(s,r)=>!!r&&r.plan?.company_id===s.company&&r.plan?.prepared_by===s.user&&r.original?.company_id===s.company&&await released()&&await verifyFresh(s,r.original)===true&&authorizedWriteGrant(await resolveGrant(r.original),r.original);
 return {
  async prepare(s,id){
   try{
    if(!scoped(s,id)||!await released())return blocked("credit_release_locked");
    const reserved=await rpc("erp_credit_reserve_number",args(s,id));
    if(reserved?.draft_id!==id||reserved.company_id!==s.company)return blocked();
    const r=await load(s,id);
    if(!await fresh(s,r)||r.plan.id!==id||!["number_reserved","validated"].includes(r.issuance?.status))return blocked();
    const c=await buildCreditCandidate(r.plan,r.original,r.review);
    if(c.status!=="candidate_prepared")return blocked(c.reason);
    const checked=await validation(c,r.plan,r.original,r.review);
    if(checked.status!=="validated_candidate"||!checked.response||!await fresh(s,r))return blocked(checked.reason??"credit_validation_unconfirmed");
    const stored=await rpc("erp_credit_store_validation",{...args(s,id),p_payload:c.payload,p_response:checked.response});
    if(stored?.status!=="validated"||!bound(stored,c))return blocked("validation_storage_unconfirmed");
    return {status:"confirmation_required",draft_id:id,credit_note_number:c.credit_note_number,payload_sha256:c.payload_sha256,net_fils:c.net_fils,vat_fils:c.vat_fils,total_fils:c.total_fils,send_enabled:true};
   }catch{return blocked("credit_validation_unavailable");}
  },
  async confirm(s,request){
   let claimed=false;
   const id=request?.draft_id;
   try{
    if(!scoped(s,id)||request.confirmed!==true||!hash(request.payload_sha256)||!await released())return blocked("credit_release_locked");
    const r=await load(s,id);
    if(!await fresh(s,r)||r.plan.id!==id)return blocked();
    const c=await buildCreditCandidate(r.plan,r.original,r.review);
    if(c.status!=="candidate_prepared"||c.payload_sha256!==request.payload_sha256||!bound(r.issuance,c)||r.issuance.status!=="validated")return blocked("credit_validation_changed");
    const q=await rpc("erp_credit_claim",{...args(s,id),p_hash:c.payload_sha256});
    if(q?.status!=="submitting"||!bound(q,c))return {status:"submission_unconfirmed",draft_id:id,send_enabled:false};
    claimed=true;
    const after=await load(s,id);
    if(!await fresh(s,after)||!bound(after.issuance,c)||after.issuance.status!=="submitting")throw Error("Fresh credit check failed");
    const result=await fetcher("https://api.wafeq.com/ae/v1/credit-notes",{method:"POST",redirect:"error",signal:AbortSignal.timeout(15000),headers:{Authorization:"Api-Key "+key,"x-ae-taxpayer-id":q.taxpayer_id,"x-ae-grant-id":q.grant_id,Accept:"application/json","Content-Type":"application/json",Prefer:"respond-async","Idempotency-Key":q.idempotency_key},body:q.payload});
    let receipt=null;
    if([200,202].includes(result.status)){
      const raw=await result.text();
      if(raw.length<=262144)receipt=acceptance(result.status,JSON.parse(raw));
    }else await result.body?.cancel();
    // The claim already enqueued a durable read-only check. Even a receipt
    // cannot authorize posting until the independent document is matched.
    await rpc("erp_credit_mark_uncertain",{p_company:s.company,p_draft:id});
    return {status:receipt&&receipt.submission_status!=="reporting_only"?"receipt_received_verification_pending":"submission_unconfirmed",draft_id:id,send_enabled:false};
   }catch{
    if(claimed){try{await rpc("erp_credit_mark_uncertain",{p_company:s.company,p_draft:id});}catch{/* durable claim remains */}}
    return {status:"submission_unconfirmed",...(uuid(id)?{draft_id:id}:{}),send_enabled:false};
   }
  }
 };
}
