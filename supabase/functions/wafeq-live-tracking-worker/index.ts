import {createConfiguredEdgeReporter} from "../_shared/edge_incident.mjs";
const reportEdgeIncident=createConfiguredEdgeReporter();
import {createTrackingHandler} from "./worker.mjs";
const base=Deno.env.get("SUPABASE_URL")??"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
const enabled=Deno.env.get("WAFEQ_LIVE_TRACKING_ENABLED")==="true"&&base.startsWith("https://")&&!!service;
async function rpc(name:string,args:Record<string,unknown>){
 const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json",Accept:"application/json"},body:JSON.stringify(args)});
 if(!r.ok){await r.body?.cancel();throw Error("Worker storage unavailable");}
 return await r.json();
}
Deno.serve(createTrackingHandler({
 incident:(operation:string,reason:string)=>reportEdgeIncident("wafeq-live-tracking-worker",operation,reason),
 enabled,secret:Deno.env.get("WAFEQ_LIVE_TRACKING_WORKER_SECRET")??"",key:Deno.env.get("WAFEQ_LIVE_API_KEY")??"",xmlDownloadHost:(Deno.env.get("WAFEQ_LIVE_XML_DOWNLOAD_HOST")??"").trim().toLowerCase(),
 claim:()=>rpc("erp_live_claim_next_tracking",{}),
 active:(j:any)=>rpc("erp_live_tracking_lease_active",{p_company:j.company_id,p_submission:j.submission_id,p_lease:j.lease_token}),
 finish:(j:any,http:number,raw:unknown,retry:number|null)=>rpc("erp_live_finish_tracking",{p_company:j.company_id,p_submission:j.submission_id,p_lease:j.lease_token,p_http:http,p_raw:raw,p_retry_after:retry}),
 credit:{
   claim:()=>rpc("erp_claim_credit_check",{}),
   active:(j:any)=>rpc("erp_credit_check_active",{p_company:j.company_id,p_draft:j.draft_id,p_lease:j.lease_token}),
   finish:(j:any,r:any,d:any,retry:number,e:any)=>rpc("erp_finish_credit_check_xml",{p_company:j.company_id,p_draft:j.draft_id,p_lease:j.lease_token,p_receipt_http:r.http,p_receipt:r.body,p_doc_http:d.http,p_doc:d.body,p_retry_after:retry,p_xml:e?.xml??null,p_sha:e?.sha??null})
 },
 recovery:{
   claim:()=>rpc("erp_live_claim_recovery",{}),
   active:(j:any)=>rpc("erp_live_recovery_lease_active",{p_company:j.company_id,p_submission:j.submission_id,p_lease:j.lease_token}),
   finish:(j:any,r:any,d:any,retry:number)=>rpc("erp_live_finish_recovery",{p_company:j.company_id,p_submission:j.submission_id,p_lease:j.lease_token,p_receipt_http:r.http,p_receipt:r.body,p_document_http:d.http,p_document:d.body,p_retry_after:retry})
 }
}));
