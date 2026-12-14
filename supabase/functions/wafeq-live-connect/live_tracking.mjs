// Locked tracking candidate. No worker, timer or network requests are started here.
// Signed webhook hints are wake-up signals; only independent GET observations
// can establish current delivery and reporting state.
import {inspectPayload,matchProviderDocument} from "./live_provider.mjs";
const obj=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
const deliveryStates=new Set(["queued","sending","retrying","attention_required","sent","received_by_ap","delivered_confirmed","forwarded","rejected","failed","not_applicable"]);
const reportingStates=new Set(["not_reported","reporting","reported","rejected","withdrawn"]);
export function customerStatus(delivery,reporting){
 if(["rejected","withdrawn"].includes(reporting)||["attention_required","rejected","failed"].includes(delivery))return "needs_attention";
 if(delivery==="delivered_confirmed"&&reporting==="reported")return "delivered_and_reported";
 if(reporting==="reported")return delivery==="not_applicable"?"reported_only":"reported_delivery_pending";
 if(delivery==="delivered_confirmed")return "delivered_reporting_pending";
 if(!deliveryStates.has(delivery)||!reportingStates.has(reporting))return "status_unconfirmed";
 if(delivery==="not_applicable")return "reporting_only_pending";
 return "processing";
}
export async function observeLiveDocument(record,http,raw,observedAt){
 if(record?.status!=="accepted"||http!==200||!Number.isFinite(Date.parse(observedAt)))return null;
 const expected=await inspectPayload(record);
 if(!expected||!matchProviderDocument(raw,expected,record.document_id))return null;
 const outer=obj(raw),d=obj(outer?.document)??obj(outer?.invoice)??obj(outer?.data)??outer;
 if(!deliveryStates.has(d.delivery_status)||!reportingStates.has(d.tdd_status))return null;
 return {submission_id:record.id,document_id:record.document_id,delivery_status:d.delivery_status,reporting_status:d.tdd_status,customer_status:customerStatus(d.delivery_status,d.tdd_status),observed_at:new Date(observedAt).toISOString()};
}
export function newerObservation(previous,next){
 if(!next||!Number.isFinite(Date.parse(next.observed_at)))return previous??null;
 if(!previous)return next;
 if(previous.submission_id!==next.submission_id||previous.document_id!==next.document_id||Date.parse(next.observed_at)<=Date.parse(previous.observed_at))return previous;
 return next;
}
// Retry policy is bounded and never schedules a submission. Even completed
// documents can subsequently be rejected or withdrawn; periodic reconciliation
// and signed webhook wakeups must remain available.
export function nextCheckMs({observation=null,failures=0,http=200,retryAfterSeconds=null}={}){
 const n=Number.isSafeInteger(failures)&&failures>=0?Math.min(failures,8):0;
 const retry=Math.min(60*60*1000,30000*2**n);
 if(http===429&&Number.isFinite(retryAfterSeconds)&&retryAfterSeconds>=0)return Math.max(retry,Math.min(24*60*60*1000,Math.ceil(retryAfterSeconds*1000)));
 if(n>0||http!==200||!observation)return retry;
 if(observation.customer_status==="delivered_and_reported"||observation.customer_status==="reported_only")return 24*60*60*1000;
 if(observation.customer_status==="needs_attention")return 60*60*1000;
 return 60*1000;
}
// The future worker supplies a durable lease (one in-flight GET per document),
// actual scoped GET, append-only persistence, and durable schedule update.
// Failed reads preserve the last verified observation and back off.
export async function trackOnce(record,{gate,claim,read,save,reschedule,clock}){
 if(record?.status!=="accepted"||await gate(record)!==true)return {status:"blocked"};
 const lease=await claim(record);if(!lease)return {status:"not_claimed"};
 let observation=null,http=0,retryAfterSeconds=null;
 try{
   if(await gate(record)===true){
     const response=await read(record,record.document_id);
     http=response?.http??0;retryAfterSeconds=response?.retry_after_seconds??null;
     observation=await observeLiveDocument(record,http,response?.body,clock());
     if(observation&&(await gate(record)!==true||await save(lease,observation)!==true))observation=null;
   }
 }catch{observation=null;}
 const failures=observation?0:Math.min(8,(Number.isSafeInteger(lease.failures)&&lease.failures>=0?lease.failures:0)+1);
 const delay=nextCheckMs({observation,failures,http,retryAfterSeconds});
 const saved=await reschedule(lease,{failures,delay_ms:delay});
 return {status:saved===true?(observation?"observed":"unconfirmed"):"schedule_unconfirmed",...(observation?{observation}:{})};
}
