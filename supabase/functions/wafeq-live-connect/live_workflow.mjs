// Integrated release candidate, not exposed by the hosted Edge Function.
// RPCs are the existing transactional services; the loader is owner-only.
// The real independent legal/tax/history/current-identity gate is a required
// dependency, never inferred from an ASP validation or a local review.
import {createLiveProvider,inspectPayload,matchProviderDocument} from "./live_provider.mjs";
import {submitReserved,recoverReserved} from "./live_submission_machine.mjs";
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
const sha=v=>typeof v==="string"&&/^[0-9a-f]{64}$/.test(v);
const blocked=(reason="release_or_review_required")=>({status:"blocked",reason});
const identityKeys=["company_id","invoice_id","draft_id","source_version","evidence_sha256","payload","payload_sha256","connection_attempt_id","taxpayer_id","grant_id"];
const same=(a,b)=>!!a&&!!b&&identityKeys.every(k=>a[k]===b[k]);
export function createLiveWorkflow({rpc,key,fetcher,resolveGrant,verifyFresh,verifyRecovery}){
 if([rpc,resolveGrant,verifyFresh,verifyRecovery].some(x=>typeof x!=="function"))throw Error("Required release dependencies missing");
 const released=async()=>await rpc("erp_live_submission_release_enabled",{})===true;
 const provider=createLiveProvider({key,fetcher,resolveGrant,releaseGate:released});
 const load=(scope,kind,id)=>rpc("erp_live_load_workflow_record",{p_company:scope.company,p_user:scope.user,p_kind:kind,p_id:id});
 const scopeOk=s=>Number.isSafeInteger(s?.company)&&s.company>0&&uuid(s.user);
 const bound=(r,s)=>!!r&&r.company_id===s.company;
 const fresh=async(s,r)=>bound(r,s)&&await released()&&await verifyFresh(s,r)===true;
 const recoverable=async(s,r)=>bound(r,s)&&await released()&&await verifyRecovery(s,r)===true;
 const finish=(s,r,p)=>rpc("erp_live_finish_submission",{p_company:s.company,p_id:r.id,p_expected:r.status,p_next:p.status,p_document:p.document_id??null,p_submission:p.submission_status??null});
 return {
  async prepare(s,draftId){
   try{
    if(!scopeOk(s)||!uuid(draftId)||!await released())return blocked();
    const r=await load(s,"draft",draftId);
    if(!bound(r,s)||r.draft_id!==draftId||!await inspectPayload(r)||!await fresh(s,r))return blocked("current_review_required");
    const checked=await provider.validate(r);
    if(checked.status!=="validated")return blocked(checked.reason??"provider_validation_unavailable");
    const latest=await load(s,"draft",draftId);
    if(!same(r,latest)||!await fresh(s,latest))return blocked("draft_changed");
    const id=await rpc("erp_live_store_validation",{p_company:s.company,p_draft:draftId,p_user:s.user,p_payload:r.payload,p_hash:r.payload_sha256,p_response:checked.response,p_attempt:r.connection_attempt_id,p_taxpayer:r.taxpayer_id,p_grant:r.grant_id});
    if(!uuid(id))return blocked("validation_storage_unconfirmed");
    return {status:"confirmation_required",validation_id:id,payload_sha256:r.payload_sha256,invoice_number:checked.response.invoice_id,net_fils:r.net_fils,vat_fils:r.vat_fils,total_fils:r.total_fils};
   }catch{return blocked("validation_unavailable");}
  },
  async confirm(s,confirmation){
   // Caller must have explicitly confirmed the exact returned validation.
   // Neither arbitrary invoice payloads nor alternate idempotency keys accepted.
   let reservedId=null;
   try{
    if(!scopeOk(s)||confirmation?.confirmed!==true||!uuid(confirmation.validation_id)||!sha(confirmation.payload_sha256)||!await released())return blocked();
    const v=await load(s,"validation",confirmation.validation_id);
    if(!bound(v,s)||v.validation_id!==confirmation.validation_id||v.payload_sha256!==confirmation.payload_sha256||!await inspectPayload(v)||!await fresh(s,v))return blocked("validation_changed");
    reservedId=await rpc("erp_live_confirm_and_reserve",{p_company:s.company,p_validation:v.validation_id,p_user:s.user,p_hash:v.payload_sha256});
    if(!uuid(reservedId))return {status:"confirmation_unconfirmed"};
    const r=await load(s,"submission",reservedId);
    if(!same(v,r)||r.id!==reservedId||r.validation_id!==v.validation_id||r.approved_by!==s.user)return {status:"confirmation_unconfirmed",submission_id:reservedId};
    if(r.status==="accepted")return {status:"accepted",submission_id:r.id};
    if(r.status!=="reserved")return {status:"submission_unconfirmed",submission_id:r.id};
    let claimedRecord=null;
    const outcome=await submitReserved(r,{
     gate:x=>fresh(s,x),
     claim:async x=>{
      const q=await rpc("erp_live_claim_submission",{p_company:s.company,p_id:x.id,p_user:s.user});
      if(!q)return null;
      claimedRecord={...q,net_fils:r.net_fils,vat_fils:r.vat_fils,total_fils:r.total_fils};
      return claimedRecord;
     },
     send:async x=>{
      if(!claimedRecord||x.body!==claimedRecord.payload||x.key!==claimedRecord.idempotency_key||!await fresh(s,claimedRecord))return {http:0};
      return provider.submit(claimedRecord);
     },
     finish:(x,p)=>finish(s,x,p),
    });
    return {status:outcome.status==="accepted"?"accepted":outcome.status==="blocked"?"reserved":"submission_unconfirmed",submission_id:reservedId};
   }catch{return {status:"confirmation_unconfirmed",...(uuid(reservedId)?{submission_id:reservedId}:{})};}
  },
  async recover(s,id){
   // A recovery is read-only at the provider and does not require the
   // editable invoice to remain unchanged. Original evidence still governs.
   try{
    if(!scopeOk(s)||!uuid(id)||!await released())return blocked();
    const r=await load(s,"submission",id);
    if(!bound(r,s)||r.id!==id||!await inspectPayload(r)||!await recoverable(s,r))return blocked("recovery_authorization_required");
    if(r.status==="accepted")return {status:"accepted",submission_id:id};
    if(!["submitting","uncertain"].includes(r.status))return blocked("no_uncertain_submission");
    const expected=await inspectPayload(r);
    const outcome=await recoverReserved(r,{
     gate:x=>recoverable(s,x),
     receipt:(key,x)=>key===x.idempotency_key?provider.receipt(x):null,
     document:async(doc,x)=>{const q=await provider.document(x,doc);return q?.http===200?q.body:null;},
     match:(raw,x,doc)=>same(r,x)&&matchProviderDocument(raw,expected,doc),
     finish:(x,p)=>finish(s,x,p),
    });
    return {status:outcome.status==="accepted"?"accepted":"submission_unconfirmed",submission_id:id};
   }catch{return {status:"submission_unconfirmed",submission_id:id};}
  }
 };
}
