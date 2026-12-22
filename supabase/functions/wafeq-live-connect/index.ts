import {createConfiguredEdgeReporter} from "../_shared/edge_incident.mjs";
const reportEdgeIncident=createConfiguredEdgeReporter();
import {scopesForMode,validLiveKey,expectedTin,readLiveAuthorization,allowedScopedRpc,boundedProviderJson} from "./live_identity.mjs";
import {compareRegisteredSeller,readReachability,checkLocalArchive} from "./live_preflight.mjs";
import {paidComplete} from "./live_billing.mjs";
import {createLiveWorkflow} from "./live_workflow.mjs";
import {createCreditWorkflow} from "./credit_workflow.mjs";
import {createIncomingReader} from "./incoming_reader.mjs";
import {createIncomingWorker} from "./incoming_worker.mjs";
const AUTH="https://einvoicing.wafeq.com/oauth/authorize",TOKEN="https://einvoicing.wafeq.com/oauth/token";
const TABLE="erp_wafeq_live_connections",base=Deno.env.get("SUPABASE_URL")??"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
const clientId=Deno.env.get("WAFEQ_LIVE_CLIENT_ID")??"",clientSecret=Deno.env.get("WAFEQ_LIVE_CLIENT_SECRET")??"",key=Deno.env.get("WAFEQ_LIVE_API_KEY")??"";
const callback=base+"/functions/v1/wafeq-live-connect";
const configured=Deno.env.get("WAFEQ_LIVE_ONBOARDING_ENABLED")==="true"&&base.startsWith("https://")&&!!service&&/^ocl_[A-Za-z0-9_-]+$/.test(clientId)&&!!clientSecret&&validLiveKey(key);
const outgoingConfigured=configured&&Deno.env.get("WAFEQ_LIVE_OUTGOING_ONBOARDING_ENABLED")==="true";
const incomingConfigured=configured&&Deno.env.get("WAFEQ_INCOMING_ONBOARDING_ENABLED")==="true";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization,apikey,content-type,x-client-info","Access-Control-Allow-Methods":"POST,OPTIONS","Cache-Control":"no-store","Referrer-Policy":"no-referrer"};
const json=(body:Record<string,unknown>,status=200)=>Response.json({...body,send_enabled:false},{status,headers:cors});
const page=(message:string,status=200)=>new Response(message,{status,headers:{"Content-Type":"text/plain; charset=utf-8","Cache-Control":"no-store","Referrer-Policy":"no-referrer","X-Content-Type-Options":"nosniff"}});
const now=()=>new Date().toISOString();
const bytes=(n:number)=>crypto.getRandomValues(new Uint8Array(n));
const b64=(data:Uint8Array)=>btoa(String.fromCharCode(...data)).replaceAll("+","-").replaceAll("/","_").replace(/=+$/,"");
const digest=async(s:string)=>new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s)));
const hex=(data:Uint8Array)=>Array.from(data,x=>x.toString(16).padStart(2,"0")).join("");
async function db(table:string,filters:Record<string,string>,method="GET",body?:unknown){
  const r=await fetch(base+"/rest/v1/"+table+"?"+new URLSearchParams(filters),{method,redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json",Prefer:"return=representation"},...(body===undefined?{}:{body:JSON.stringify(body)})});
  if(!r.ok){await r.body?.cancel();throw Error("storage unavailable");}
  const data=await r.json();if(!Array.isArray(data))throw Error("invalid response");return data;
}
async function caller(req:Request){
  const auth=req.headers.get("Authorization")??"";
  if(!/^Bearer [^ ]+$/.test(auth))return null;
  const r=await fetch(base+"/auth/v1/user",{redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:auth}});
  if(!r.ok){await r.body?.cancel();return null;}
  const u=await r.json();return typeof u.id==="string"&&/^[a-f0-9-]{36}$/i.test(u.id)?u.id:null;
}
// Validate the original JWT through PostgREST and check its current session,
// active membership and company scope in one boolean-only database call.
async function requestAccess(req:Request,user:string,company:number){
  if(!validUuid(user)||!Number.isSafeInteger(company)||company<=0)return false;
  const authorization=req.headers.get("Authorization")??"";
  const publicKey=Deno.env.get("SUPABASE_ANON_KEY")??"";
  if(!publicKey||!/^Bearer [^ ]+$/.test(authorization))return false;
  try{
    const r=await fetch(base+"/rest/v1/rpc/erp_current_live_admin_session",{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:publicKey,Authorization:authorization,"Content-Type":"application/json"},body:JSON.stringify({p_company:company})});
    if(!r.ok){await r.body?.cancel();return false;}
    return await r.json()===true;
  }catch{return false;}
}
// Use the original JWT to read the same entitlement used by the ERP.
async function liveBilling(req:Request,company:number){
  const authorization=req.headers.get("Authorization")??"";
  const publicKey=Deno.env.get("SUPABASE_ANON_KEY")??"";
  if(!publicKey||!/^Bearer [^ ]+$/.test(authorization))return false;
  try{
    const r=await fetch(base+"/rest/v1/rpc/erp_my_subscription",{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:publicKey,Authorization:authorization,"Content-Type":"application/json"},body:"{}"});
    if(!r.ok){await r.body?.cancel();return false;}
    return paidComplete(await r.json(),company);
  }catch{return false;}
}
// Read-only registers use the original authenticated JWT, never a service
// credential or a caller-supplied actor. The database revalidates the current
// session and company in the same transaction as the financial register read.
async function readSessionRegister(req:Request,company:number,register:"outgoing"|"credit"|"incoming"|"payables"){
  const authorization=req.headers.get("Authorization")??"";
  const publicKey=Deno.env.get("SUPABASE_ANON_KEY")??"";
  if(!publicKey||!/^Bearer [^ ]+$/.test(authorization)||!Number.isSafeInteger(company)||company<=0||company>2147483647)throw Error("Register authorization unavailable");
  return fetch(base+"/rest/v1/rpc/erp_session_live_register",{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:publicKey,Authorization:authorization,"Content-Type":"application/json"},body:JSON.stringify({p_company:company,p_register:register})});
}
// Fixed JWT-bound accounting entry points. No actor parameter or service key
// is forwarded. Database execute grants remain revoked until separate release.
const accountingMutationNames=Object.freeze({
 review_incoming:"erp_session_incoming_review",
 review_incoming_vat:"erp_session_incoming_vat",
 post_incoming_expense:"erp_session_incoming_expense",
 record_supplier_payment:"erp_session_supplier_payment",
 reverse_supplier_payment:"erp_session_supplier_reversal",
});
type AccountingMutation=keyof typeof accountingMutationNames;
async function sessionAccountingMutation(req:Request,company:number,action:AccountingMutation,args:Record<string,unknown>){
  const authorization=req.headers.get("Authorization")??"";
  const publicKey=Deno.env.get("SUPABASE_ANON_KEY")??"";
  if(!publicKey||!/^Bearer [^ ]+$/.test(authorization)||!Number.isSafeInteger(company)||company<=0||company>2147483647||
     !Object.hasOwn(accountingMutationNames,action)||Object.hasOwn(args,"p_user")||Object.hasOwn(args,"p_company")||Object.hasOwn(args,"p_confirmed"))throw Error("Accounting authorization unavailable");
  return fetch(base+"/rest/v1/rpc/"+accountingMutationNames[action],{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:publicKey,Authorization:authorization,"Content-Type":"application/json"},body:JSON.stringify({...args,p_company:company,p_confirmed:true})});
}
// OAuth callback has no user JWT; it retains its own single-use state,
// membership and company identity checks. Scheduler uses leased job scope.
async function activeAccess(user:string,company:number){
  const m=await db("erp_members",{select:"user_id",user_id:"eq."+user,active:"eq.true",role:"eq.admin",limit:"1"});
  if(m.length!==1)return false;
  const a=await db("erp_company_access",{select:"company_id",user_id:"eq."+user,company_id:"eq."+company,limit:"1"});return a.length===1;
}
async function companyIdentity(company:number){
  const [p,c]=await Promise.all([db("erp_einvoice_company_profiles",{select:"tin,street,city,emirate",company_id:"eq."+company,limit:"1"}),db("erp_company",{select:"legal_name,trn,address",id:"eq."+company,limit:"1"})]);
  return {profile:p[0],company:c[0],tin:expectedTin(p[0],c[0])};
}
async function companyTin(company:number){return (await companyIdentity(company)).tin;}
function providerHeaders(row:any){return {Authorization:"Api-Key "+key,"x-ae-taxpayer-id":row.taxpayer_id,"x-ae-grant-id":row.grant_id,Accept:"application/json"};}
async function stillAuthorized(req:Request,user:string,company:number,row:any,identity:any){
  if(!await requestAccess(req,user,company))return false;
  const [fresh,fields]=await Promise.all([rowFor(company),companyIdentity(company)]);
  return !!fresh&&fresh.attempt_id===row.attempt_id&&fresh.grant_id===row.grant_id&&fresh.taxpayer_id===row.taxpayer_id&&fresh.status==="authorized"&&fresh.requested_mode===row.requested_mode&&JSON.stringify(fresh.approved_scopes)===JSON.stringify(row.approved_scopes)&&JSON.stringify(fields)===JSON.stringify(identity)&&fields.tin===row.tin;
}
async function registeredSeller(row:any,identity:any){
  const response=await fetch("https://api.wafeq.com/ae/v1/settings/profile",{method:"GET",redirect:"error",signal:AbortSignal.timeout(10000),headers:providerHeaders(row)});
  if(response.status!==200){await response.body?.cancel();return "unconfirmed";}
  return compareRegisteredSeller(await boundedProviderJson(response),identity.company,identity.profile);
}
const validUuid=(v:unknown):v is string=>typeof v==="string"&&/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(v);
async function checkDraft(req:Request,user:string,company:number,row:any,draftId:unknown){
  const stop=(reason:string,extra:Record<string,unknown>={})=>json({status:"blocked",reason,...extra});
  if(!validUuid(draftId))return stop("draft_unavailable");
  const identity=await companyIdentity(company);
  if(!identity.tin||!await stillAuthorized(req,user,company,row,identity))return stop("live_setup_required");
  const drafts=await db("erp_einvoice_local_drafts",{select:"id,invoice_id,content_sha256,evidence",company_id:"eq."+company,id:"eq."+draftId,limit:"1"});
  if(drafts.length!==1)return stop("draft_unavailable");
  const saved=drafts[0];
  const reviews=await db("erp_einvoice_local_reviews",{select:"draft_id,evidence_sha256,send_enabled",draft_id:"eq."+draftId,limit:"1"});
  const local=checkLocalArchive(saved,reviews[0],identity.company,identity.profile);
  if(!local.participant)return stop(local.reason??"local_review_required");
  // Reuse the authoritative current-data reconstruction. No financial payload
  // leaves Supabase. The caller's session and company authorization are checked again.
  const recheck=async()=>{
    const r=await fetch(base+"/functions/v1/wafeq-sandbox-connect",{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{apikey:service,Authorization:req.headers.get("Authorization")??"","Content-Type":"application/json"},body:JSON.stringify({company_id:company,action:"recheck_local_draft",draft_id:draftId})});
    if(r.status!==200){await r.body?.cancel();return false;}
    const v=await r.json();return v.status==="local_evidence_matches"&&v.send_enabled===false;
  };
  if(!await recheck())return stop("local_evidence_changed");
  if(!await stillAuthorized(req,user,company,row,identity))return stop("live_setup_required");
  const seller=await registeredSeller(row,identity);
  if(seller!=="matched")return stop("registered_seller_review",{seller_status:seller});
  if(!await stillAuthorized(req,user,company,row,identity))return stop("live_setup_required");
  // Only the buyer's electronic address is looked up, never the invoice.
  const r=await fetch("https://api.wafeq.com/ae/v1/recipients/"+encodeURIComponent(local.participant)+"/reachability",{method:"GET",redirect:"error",signal:AbortSignal.timeout(10000),headers:providerHeaders(row)});
  let buyer="unknown";
  if(r.status===200)buyer=readReachability(await boundedProviderJson(r),local.participant);
  else await r.body?.cancel();
  if(!await recheck()||!await stillAuthorized(req,user,company,row,identity))return stop("local_evidence_changed");
  if(buyer!=="reachable")return stop(buyer==="not_reachable"?"buyer_not_reachable":"buyer_lookup_unconfirmed",{seller_status:seller,buyer_status:buyer});
  return json({status:"identity_checks_matched",seller_status:seller,buyer_status:buyer,checked_at:now(),requirements:["buyer_legal_identity_review","tax_scope_review","prior_einvoice_and_credit_review","live_write_grant","asp_validation","production_release"]});
}
async function rowFor(company:number){return (await db(TABLE,{select:"*",company_id:"eq."+company,limit:"1"}))[0];}
const stateOf=(r:any,tin:string|null)=>!r?"not_connected":r.status==="authorized"?r.tin===tin?(r.requested_mode==="outgoing"?"authorized_outgoing":"authorized_read_only"):"identity_changed":r.status==="failed"||Date.parse(r.expires_at)<=Date.now()?"retry":r.status;
async function incomingRpc(name:string,args:Record<string,unknown>){
 const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(args)});
 if(!r.ok){await r.body?.cancel();throw Error("Inbound storage unavailable");}return await r.json();
}
async function handleIncomingCallback(q:URLSearchParams,hash:string){
 if(!incomingConfigured)return page("Invalid or expired authorization.",400);
 let row:any;
 try{row=await incomingRpc("erp_incoming_auth_claim",{p_hash:hash});}catch{return page("Inbound authorization unavailable.",503);}
 if(!row?.attempt_id||!row.pkce_verifier)return page("Invalid or expired authorization.",400);
 const finish=(verified:any)=>incomingRpc("erp_incoming_auth_finish",{p_id:row.attempt_id,p_ok:!!verified,p_taxpayer:verified?.taxpayer_id??null,p_grant:verified?.grant_id??null,p_tin:verified?.tin??null,p_scopes:verified?scopesForMode("incoming"):null});
 try{
  const codes=q.getAll("code");
  if(q.has("error")||codes.length!==1||!codes[0]||codes[0].length>4096||!await activeAccess(row.initiator,row.company_id)||await companyTin(row.company_id)!==row.expected_tin){await finish(null);return page("Inbound authorization declined or identity changed.",400);}
  const r=await fetch(TOKEN,{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{"Content-Type":"application/x-www-form-urlencoded",Accept:"application/json"},body:new URLSearchParams({grant_type:"authorization_code",client_id:clientId,client_secret:clientSecret,code:codes[0],redirect_uri:callback,code_verifier:row.pkce_verifier})});
  if(!r.ok){await r.body?.cancel();await finish(null);return page("Inbound authorization failed. Review Wafeq.",400);}
  const verified=readLiveAuthorization(await boundedProviderJson(r),row);
  if(!verified||!await activeAccess(row.initiator,row.company_id)||await companyTin(row.company_id)!==row.expected_tin){await finish(null);return page("Inbound permissions or identity did not match.",400);}
  return await finish(verified)===true?page("Inbound grant recorded. Return to ERP and refresh. Automatic retrieval remains disabled."):page("Inbound grant could not be recorded. Review Wafeq.",400);
 }catch{try{await finish(null);}catch{/* no provider data logged */}return page("Inbound authorization unavailable.",503);}
}
async function handleCallback(req:Request){
  if(!configured)return page("Live setup is disabled.",503);
  const q=new URL(req.url).searchParams,states=q.getAll("state"),codes=q.getAll("code");
  if(states.length!==1||!/^[A-Za-z0-9_-]{43}$/.test(states[0]))return page("Invalid or expired authorization.",400);
  const hash=hex(await digest(states[0]));
  const row=(await db(TABLE,{select:"*",state_hash:"eq."+hash,status:"eq.pending",expires_at:"gt."+now(),limit:"1"}))[0];
  if(!row||!row.pkce_verifier)return handleIncomingCallback(q,hash);
  if(row.requested_mode==="outgoing"&&!outgoingConfigured)return page("Outgoing authorization disabled.",503);
  const claimed=await db(TABLE,{attempt_id:"eq."+row.attempt_id,status:"eq.pending",state_hash:"eq."+hash,expires_at:"gt."+now()},"PATCH",{status:"exchanging",state_hash:null,pkce_verifier:null,updated_at:now()});
  if(claimed.length!==1)return page("Authorization already used.",400);
  const finish=(fields:Record<string,unknown>)=>db(TABLE,{attempt_id:"eq."+row.attempt_id,status:"eq.exchanging",expires_at:"gt."+now()},"PATCH",{...fields,updated_at:now()});
  const fail=async()=>{try{await finish({status:"failed"});}catch{/* never log provider data */}};
  try{
    if(q.has("error")||codes.length!==1||!codes[0]||codes[0].length>4096||!await activeAccess(row.initiator,row.company_id)||await companyTin(row.company_id)!==row.expected_tin){await fail();return page("Authorization declined, expired or company identity changed.",400);}
    const r=await fetch(TOKEN,{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{"Content-Type":"application/x-www-form-urlencoded",Accept:"application/json"},body:new URLSearchParams({grant_type:"authorization_code",client_id:clientId,client_secret:clientSecret,code:codes[0],redirect_uri:callback,code_verifier:row.pkce_verifier})});
    if(!r.ok){await r.body?.cancel();await fail();return page("Live authorization failed. Review your Wafeq portal.",400);}
    const verified=readLiveAuthorization(await boundedProviderJson(r),row);
    if(!verified||!await activeAccess(row.initiator,row.company_id)||await companyTin(row.company_id)!==row.expected_tin){await fail();return page("Live taxpayer identity or permissions did not match. Review the grant in Wafeq.",400);}
    const saved=await finish({status:"authorized",...verified,approved_scopes:scopesForMode(row.requested_mode)});
    return saved.length===1?page("Live authorization recorded. Return to ERP and refresh. Sending is disabled."):page("Authorization expired. Review your Wafeq grant.",400);
  }catch{await fail();return page("Live authorization unavailable. Return to ERP.",503);}
}
const incomingWorker=createIncomingWorker({
 enabled:configured&&Deno.env.get("WAFEQ_LIVE_INCOMING_ENABLED")==="true"&&Deno.env.get("WAFEQ_INCOMING_AUTO_SYNC_ENABLED")==="true",
 secret:Deno.env.get("WAFEQ_INCOMING_WORKER_SECRET")??"",key,approvedHost:(Deno.env.get("WAFEQ_LIVE_XML_DOWNLOAD_HOST")??"").trim().toLowerCase(),
 rpc:async(name:string,args:Record<string,unknown>)=>{
   const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(args)});
   if(!r.ok){await r.body?.cancel();throw Error("Incoming worker unavailable");}return await r.json();
 }
});
Deno.serve(async req=>{
  if(req.headers.has("x-erp-incoming-worker-secret"))return incomingWorker(req);
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
  try{
    if(req.method==="GET")return await handleCallback(req);
    if(req.method!=="POST")return json({error:"Method not allowed"},405);
    const user=await caller(req);if(!user)return json({error:"Authentication required"},401);
    const reader=req.body?.getReader();
    if(!reader)return json({error:"Invalid request"},400);
    const chunks:Uint8Array[]=[];let size=0;
    try{while(true){const part=await reader.read();if(part.done)break;size+=part.value.byteLength;if(size>8192){await reader.cancel();return json({error:"Invalid request"},400);}chunks.push(part.value);}}finally{reader.releaseLock();}
    const data=new Uint8Array(size);let pos=0;for(const chunk of chunks){data.set(chunk,pos);pos+=chunk.length;}
    let d:any;
    try{d=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(data));}catch{return json({error:"Invalid request"},400);}
    if(!d||typeof d!=="object"||Array.isArray(d))return json({error:"Invalid request"},400);
    const company=d.company_id;
    if(!Number.isSafeInteger(company)||company<=0||company>2147483647||!["status","start","start_outgoing","probe","check_draft","list_submissions","list_credit_workspace","list_incoming_workspace","start_incoming","set_incoming_auto_sync","sync_incoming_page","review_incoming","list_supplier_payables","review_incoming_vat","post_incoming_expense","record_supplier_payment","reverse_supplier_payment","export_credit_document","plan_credit","abandon_credit","prepare_credit","confirm_credit","post_credit","prepare_submission","confirm_submission","recover_submission"].includes(d.action))return json({error:"Invalid request"},400);
    if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
    if(["plan_credit","abandon_credit","prepare_credit","confirm_credit","post_credit"].includes(d.action)){
      // Every mutation remains behind independent environment and database locks.
      if(!outgoingConfigured||Deno.env.get("WAFEQ_LIVE_SUBMISSION_ENABLED")!=="true"||Deno.env.get("WAFEQ_LIVE_CREDIT_ENABLED")!=="true")return json({status:"blocked",reason:"credit_release_locked"});
      const rpc=async(name:string,args:Record<string,unknown>)=>{
        if(!allowedScopedRpc("credit",name,args,company,user)||!await requestAccess(req,user,company))throw Error("Session authorization unavailable");
        const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(15000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(args)});
        if(!r.ok){await r.body?.cancel();throw Error("credit storage unavailable");}
        return await r.json();
      };
      try{
        if(await rpc("erp_live_credit_draft_enabled",{})!==true)return json({status:"blocked",reason:"credit_release_locked"});
        if(d.action==="plan_credit"){
          if(!validUuid(d.original_submission_id)||!validUuid(d.request_id)||!Number.isSafeInteger(d.net_fils)||d.net_fils<=0||typeof d.reason!=="string"||d.reason.length>800)return json({error:"Invalid credit request"},400);
          const r=await rpc("erp_prepare_live_credit_draft",{p_company:company,p_user:user,p_original:d.original_submission_id,p_request:d.request_id,p_net:d.net_fils,p_reason:d.reason});
          if(r?.company_id!==company||!await requestAccess(req,user,company))return json({error:"Credit plan unavailable"},403);
          return json({status:r.status,draft_id:r.id,net_fils:r.net_fils,vat_fils:r.vat_fils,total_fils:r.total_fils,financial_posted:false,company_id:company,environment:"live"});
        }
        if(!validUuid(d.draft_id))return json({error:"Invalid draft"},400);
        if(d.action==="abandon_credit"){
          if(typeof d.reason!=="string"||d.reason.length>800)return json({error:"Invalid reason"},400);
          const r=await rpc("erp_abandon_live_credit_draft",{p_company:company,p_user:user,p_draft:d.draft_id,p_reason:d.reason});
          return json({status:r?.status,draft_id:d.draft_id,company_id:company,environment:"live",financial_posted:false});
        }
        if(await rpc("erp_live_credit_issue_enabled",{})!==true||await rpc("erp_live_submission_release_enabled",{})!==true)return json({status:"blocked",reason:"credit_release_locked"});
        if(d.action==="post_credit"){
          if(d.confirmed!==true||!validUuid(d.observation_id)||Deno.env.get("WAFEQ_LIVE_CREDIT_POSTING_ENABLED")!=="true"||await rpc("erp_live_credit_posting_enabled",{})!==true)return json({status:"blocked",reason:"credit_posting_locked"});
          const r=await rpc("erp_post_einvoice_credit",{p_company:company,p_user:user,p_draft:d.draft_id,p_observation:d.observation_id});
          return json({status:r?.status,draft_id:d.draft_id,company_id:company,environment:"live",financial_posted:r?.status==="posted"});
        }
        const resolveGrant=async(record:any)=>{
          if(record.company_id!==company||!await requestAccess(req,user,company))return null;
          const [g,identity]=await Promise.all([rowFor(company),companyIdentity(company)]);
          if(!g||g.status!=="authorized"||g.requested_mode!=="outgoing"||g.tin!==identity.tin)return null;
          return {active:true,environment:"live",company_id:company,connection_attempt_id:g.attempt_id,taxpayer_id:g.taxpayer_id,grant_id:g.grant_id,scopes:g.approved_scopes};
        };
        const verifyFresh=async(_scope:any,original:any)=>{
          if(await rpc("erp_credit_review_current",{p_company:company,p_user:user,p_draft:d.draft_id})!==true)return false;
          const g=await rowFor(company);
          if(!g||g.attempt_id!==original.connection_attempt_id||g.grant_id!==original.grant_id||g.taxpayer_id!==original.taxpayer_id)return false;
          const checked=await (await checkDraft(req,user,company,g,original.draft_id)).json();
          return checked.status==="identity_checks_matched"&&checked.seller_status==="matched"&&checked.buyer_status==="reachable"&&await rpc("erp_credit_review_current",{p_company:company,p_user:user,p_draft:d.draft_id})===true;
        };
        const flow=createCreditWorkflow({rpc,key,resolveGrant,verifyFresh});
        const result=d.action==="prepare_credit"?await flow.prepare({company,user},d.draft_id):await flow.confirm({company,user},{confirmed:d.confirmed,draft_id:d.draft_id,payload_sha256:d.payload_sha256});
        return Response.json({...result,company_id:company,environment:"live",financial_posted:false},{headers:cors});
      }catch{return json({status:"blocked",reason:"credit_operation_unavailable"});}
    }
    if(d.action==="export_credit_document"){
      if(!validUuid(d.draft_id))return json({error:"Invalid credit draft"},400);
      const response=await fetch(base+"/rest/v1/rpc/erp_credit_export_document",{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_company:company,p_user:user,p_draft:d.draft_id})});
      if(!response.ok){await response.body?.cancel();return json({status:"blocked",reason:"verified_export_unavailable"});}
      const r=await response.json();
      if(!r||r.company_id!==company||r.draft_id!==d.draft_id||r.environment!=="live"||r.status!=="verified_credit_document"||r.xml_verified!==true||r.send_enabled!==false||typeof r.xml_text!=="string"||new TextEncoder().encode(r.xml_text).length>262144||hex(await digest(r.xml_text))!==r.xml_sha256||!await requestAccess(req,user,company))return json({status:"blocked",reason:"verified_export_unavailable"});
      return json(r);
    }
    if(["list_supplier_payables","review_incoming_vat","post_incoming_expense","record_supplier_payment","reverse_supplier_payment"].includes(d.action)){
      const rpc=async(name:string,args:Record<string,unknown>)=>{
        if(!allowedScopedRpc("supplier",name,args,company,user)||!await requestAccess(req,user,company))throw Error("Session authorization unavailable");
        const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(args)});
        if(!r.ok){await r.body?.cancel();throw Error("Supplier accounting unavailable");}
        return await r.json();
      };
      const scope={p_company:company,p_user:user};
      const enabled=async()=>Deno.env.get("WAFEQ_LIVE_INCOMING_ENABLED")==="true"&&Deno.env.get("WAFEQ_INCOMING_ACCOUNTING_ENABLED")==="true"&&await rpc("erp_incoming_accounting_access",scope)===true;
      try{
        if(d.action==="list_supplier_payables"){
          const response=await readSessionRegister(req,company,"payables");
          if(!response.ok){await response.body?.cancel();return json({error:"Payables unavailable"},response.status===403||response.status===401?403:503);}
          const result=await response.json();
          if(result?.company_id!==company||result.environment!=="live"||!Array.isArray(result.rows)||result.rows.some((x:any)=>x.company_id!==company)||!await requestAccess(req,user,company))return json({error:"Payables unavailable"},403);
          let ready=false;try{ready=await enabled();}catch{/* locked */}
          return json({...result,payment_enabled:ready});
        }
        if(!await enabled()||d.confirmed!==true)return json({status:"blocked",reason:"incoming_accounting_locked"});
        let result;
        const doc={p_document:d.document_id};
        const mutate=async(action:AccountingMutation,args:Record<string,unknown>)=>{
          if(!await requestAccess(req,user,company))throw Error("Session authorization unavailable");
          const response=await sessionAccountingMutation(req,company,action,args);
          if(!response.ok){await response.body?.cancel();throw Error("Supplier accounting unavailable");}
          return await response.json();
        };
        if(d.action!=="reverse_supplier_payment"&&!validUuid(d.document_id))return json({error:"Invalid document"},400);
        if(d.action==="review_incoming_vat"){
          if(!Number.isSafeInteger(d.recoverable_fils)||d.recoverable_fils<0||typeof d.evidence_sha256!=="string"||! /^[a-f0-9]{64}$/.test(d.evidence_sha256)||typeof d.reference!=="string"||d.reference.length>800||d.supply_verified!==true||typeof d.tax_period_confirmed!=="boolean"||typeof d.payment_intention_confirmed!=="boolean")return json({error:"Invalid VAT review"},400);
          result=await mutate("review_incoming_vat",{...doc,p_hash:d.evidence_sha256,p_recoverable:d.recoverable_fils,p_reference:d.reference,p_supply:d.supply_verified,p_period:d.tax_period_confirmed,p_payment:d.payment_intention_confirmed});
        }else if(d.action==="post_incoming_expense"){
          if(typeof d.evidence_sha256!=="string"||! /^[a-f0-9]{64}$/.test(d.evidence_sha256)||!["material","admin"].includes(d.kind)||typeof d.description!=="string"||d.description.length>800||!Array.isArray(d.allocations)||d.allocations.length>200)return json({error:"Invalid expense"},400);
          result=await mutate("post_incoming_expense",{...doc,p_hash:d.evidence_sha256,p_kind:d.kind,p_description:d.description,p_allocations:d.allocations});
        }else if(d.action==="record_supplier_payment"){
          if(!validUuid(d.request_id)||!Number.isSafeInteger(d.amount_fils)||d.amount_fils<=0||typeof d.payment_date!=="string"||! /^\d{4}-\d{2}-\d{2}$/.test(d.payment_date)||typeof d.reference!=="string"||d.reference.length>150)return json({error:"Invalid payment"},400);
          result=await mutate("record_supplier_payment",{...doc,p_request:d.request_id,p_amount:d.amount_fils,p_date:d.payment_date,p_reference:d.reference});
        }else{
          if(!validUuid(d.payment_id)||typeof d.reason!=="string"||d.reason.length>800)return json({error:"Invalid reversal"},400);
          result=await mutate("reverse_supplier_payment",{p_payment:d.payment_id,p_reason:d.reason});
        }
        if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
        return json({...result,company_id:company,environment:"live"});
      }catch{return json({status:"blocked",reason:"incoming_accounting_unavailable"});}
    }
    if(d.action==="start_incoming"){
      if(!incomingConfigured||d.confirmed!==true||d.cost_acknowledged!==true)return json({status:"blocked",reason:"inbound_consent_locked"});
      const tin=await companyTin(company);
      if(!tin)return json({error:"Confirm company TIN and TRN"},409);
      const stateToken=b64(bytes(32)),verifier=b64(bytes(64)),attempt=crypto.randomUUID(),external="almaskan-inbound-"+attempt;
      if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
      if(await incomingRpc("erp_incoming_auth_start",{p_company:company,p_user:user,p_id:attempt,p_tin:tin,p_hash:hex(await digest(stateToken)),p_verifier:verifier})!==true)return json({status:"blocked",reason:"inbound_authorization_unavailable"});
      const url=new URL(AUTH);
      url.search=new URLSearchParams({response_type:"code",client_id:clientId,redirect_uri:callback,scope:scopesForMode("incoming").join(" "),state:stateToken,code_challenge:b64(await digest(verifier)),code_challenge_method:"S256",grant_label:"Al Maskan ERP incoming invoices",external_id:external,tin_hint:tin}).toString();
      return json({authorization_url:url.toString(),company_id:company,environment:"live"});
    }
    if(d.action==="set_incoming_auto_sync"){
      if(d.confirmed!==true||typeof d.enabled!=="boolean"||(d.enabled&&(!configured||Deno.env.get("WAFEQ_INCOMING_AUTO_SYNC_ENABLED")!=="true"||Deno.env.get("WAFEQ_LIVE_INCOMING_ENABLED")!=="true"||d.cost_acknowledged!==true)))return json({status:"blocked",reason:"incoming_sync_locked"});
      try{
        if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
        const r=await incomingRpc("erp_incoming_set_auto_sync",{p_company:company,p_user:user,p_enabled:d.enabled});
        return json({...r,company_id:company,environment:"live"});
      }catch{return json({status:"blocked",reason:"incoming_sync_unavailable"});}
    }
    if(d.action==="sync_incoming_page"){
      if(!configured||Deno.env.get("WAFEQ_LIVE_INCOMING_ENABLED")!=="true")return json({status:"blocked",reason:"incoming_release_locked"});
      const rpc=async(name:string,args:Record<string,unknown>)=>{
        if(!allowedScopedRpc("inbound",name,args,company,user)||!await requestAccess(req,user,company))throw Error("Session authorization unavailable");
        const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(15000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(args)});
        if(!r.ok){await r.body?.cancel();throw Error("Incoming storage unavailable");}
        return await r.json();
      };
      const read=createIncomingReader({key,approvedHost:(Deno.env.get("WAFEQ_LIVE_XML_DOWNLOAD_HOST")??"").trim().toLowerCase(),
        loadGrant:async(s:any)=>await requestAccess(req,user,company)?rpc("erp_incoming_load_grant",{p_company:company,p_user:user}):null,
        ingest:async(s:any,attempt:string,meta:any,xml:string)=>rpc("erp_incoming_ingest_xml",{p_company:company,p_user:user,p_attempt:attempt,p_meta:meta,p_xml:xml})});
      const result=await read({company,user},d.offset??0);
      return json({...result,company_id:company,environment:"live"});
    }
    if(d.action==="review_incoming"){
      if(Deno.env.get("WAFEQ_LIVE_INCOMING_ENABLED")!=="true")return json({status:"blocked",reason:"incoming_release_locked"});
      if(!validUuid(d.document_id)||typeof d.evidence_sha256!=="string"||! /^[a-f0-9]{64}$/.test(d.evidence_sha256)||!["approved_for_accounting_review","excluded"].includes(d.decision)||typeof d.reason!=="string"||d.reason.trim().length<8||d.reason.length>800)return json({error:"Invalid review"},400);
      if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
      if(d.confirmed!==true)return json({status:"blocked",reason:"review_confirmation_required"});
      const r=await sessionAccountingMutation(req,company,"review_incoming",{p_document:d.document_id,p_hash:d.evidence_sha256,p_decision:d.decision,p_reason:d.reason,p_project:null});
      if(!r.ok){await r.body?.cancel();return json({status:"blocked",reason:"review_unavailable"});}
      const result=await r.json();
      if(!result||result.id!==d.document_id||result.status!==d.decision||result.financial_posted!==false||!await requestAccess(req,user,company))return json({status:"blocked",reason:"review_unconfirmed"});
      return json({...result,company_id:company,environment:"live"});
    }
    if(d.action==="list_incoming_workspace"){
      const response=await readSessionRegister(req,company,"incoming");
      if(!response.ok){await response.body?.cancel();return json({error:"Incoming workspace unavailable"},503);}
      const r=await response.json();
      if(!r||r.company_id!==company||r.environment!=="live"||r.financial_posted!==false||!Array.isArray(r.rows)||r.rows.some((x:any)=>x.company_id!==company)||!await requestAccess(req,user,company))return json({error:"Incoming workspace unavailable"},403);
      let enabled=false;
      if(configured&&Deno.env.get("WAFEQ_LIVE_INCOMING_ENABLED")==="true"){
        try{
          const grant=await fetch(base+"/rest/v1/rpc/erp_incoming_load_grant",{method:"POST",redirect:"error",signal:AbortSignal.timeout(5000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_company:company,p_user:user})});
          if(grant.ok){const g=await grant.json();enabled=g?.company_id===company&&g.scopes?.includes("inbound:read");}else await grant.body?.cancel();
        }catch{/* fail closed */}
      }
      if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
            let accounting=false;
      if(enabled&&Deno.env.get("WAFEQ_INCOMING_ACCOUNTING_ENABLED")==="true"){
        try{
          const access=await fetch(base+"/rest/v1/rpc/erp_incoming_accounting_access",{method:"POST",redirect:"error",signal:AbortSignal.timeout(5000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_company:company,p_user:user})});
          if(access.ok)accounting=await access.json()===true;else await access.body?.cancel();
        }catch{/* fail closed */}
      }
            const setup=await incomingRpc("erp_incoming_setup_status",{p_company:company,p_user:user});
      let onboarding=false;
      if(incomingConfigured&&["not_connected","retry"].includes(setup?.state)){
        try{onboarding=await incomingRpc("erp_incoming_onboarding_enabled",{})===true&&!!await companyTin(company);}catch{/* locked */}
      }
      if(setup?.company_id!==company||!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
      return json({...r,sync_enabled:enabled,review_enabled:enabled,accounting_enabled:accounting,incoming_setup:setup,onboarding_enabled:onboarding,auto_sync_available:enabled&&Deno.env.get("WAFEQ_INCOMING_AUTO_SYNC_ENABLED")==="true"});
    }
    if(d.action==="list_credit_workspace"){
      const response=await readSessionRegister(req,company,"credit");
      if(!response.ok){await response.body?.cancel();return json({error:"Credit workspace unavailable"},503);}
      const result=await response.json();
      if(!result||result.company_id!==company||result.environment!=="live"||result.send_enabled!==false||result.financial_posted!==false||!Array.isArray(result.originals)||!Array.isArray(result.plans)||[...result.originals,...result.plans].some((r:any)=>r.company_id!==company)||!await requestAccess(req,user,company))return json({error:"Credit workspace unavailable"},403);
      // Read-only UI capabilities become true only after explicit release flags
      // and the actual private gate RPC permissions are enabled.
      const flag=async(name:string)=>{
        try{
          const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(5000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:"{}"});
          if(!r.ok){await r.body?.cancel();return false;}
          return await r.json()===true;
        }catch{return false;}
      };
      const released=outgoingConfigured&&Deno.env.get("WAFEQ_LIVE_SUBMISSION_ENABLED")==="true"&&Deno.env.get("WAFEQ_LIVE_CREDIT_ENABLED")==="true";
      const planning=released&&await flag("erp_live_credit_draft_enabled");
      const issuing=planning&&await flag("erp_live_credit_issue_enabled")&&await flag("erp_live_submission_release_enabled");
      const posting=issuing&&Deno.env.get("WAFEQ_LIVE_CREDIT_POSTING_ENABLED")==="true"&&await flag("erp_live_credit_posting_enabled");
      if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
      return json({...result,planning_enabled:planning,issuance_enabled:issuing,posting_enabled:posting});
    }
    if(d.action==="list_submissions"){
      const response=await readSessionRegister(req,company,"outgoing");
      if(!response.ok){await response.body?.cancel();return json({error:"Submission register unavailable"},503);}
      const result=await response.json();
      if(!result||result.company_id!==company||result.environment!=="live"||result.send_enabled!==false||!Array.isArray(result.rows)||result.rows.some((r:any)=>r.company_id!==company)||!await requestAccess(req,user,company))return json({error:"Submission register unavailable"},403);
      return json(result);
    }
    if(["prepare_submission","confirm_submission","recover_submission"].includes(d.action)){
      if(d.action!=="recover_submission"&&!await liveBilling(req,company))return json({status:"blocked",reason:"complete_subscription_required"});
      // The hosted release remains fail-closed at both environment and SQL level.
      if(!outgoingConfigured||Deno.env.get("WAFEQ_LIVE_SUBMISSION_ENABLED")!=="true")return json({status:"blocked",reason:"production_release_locked"});
      const rpc=async(name:string,args:Record<string,unknown>)=>{
        if(!allowedScopedRpc("outgoing",name,args,company,user)||!await requestAccess(req,user,company))throw Error("Session authorization unavailable");
        const r=await fetch(base+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",signal:AbortSignal.timeout(15000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify(args)});
        if(!r.ok){await r.body?.cancel();throw Error("workflow storage unavailable");}
        return await r.json();
      };
      try{if(await rpc("erp_live_submission_release_enabled",{})!==true)return json({status:"blocked",reason:"production_release_locked"});}catch{return json({status:"blocked",reason:"production_release_locked"});}
      const resolveGrant=async(record:any)=>{
        if(record.company_id!==company||!await requestAccess(req,user,company))return null;
        const [g,identity]=await Promise.all([rowFor(company),companyIdentity(company)]);
        if(!g||g.status!=="authorized"||g.requested_mode!=="outgoing"||g.tin!==identity.tin)return null;
        return {active:true,environment:"live",company_id:company,connection_attempt_id:g.attempt_id,taxpayer_id:g.taxpayer_id,grant_id:g.grant_id,scopes:g.approved_scopes};
      };
      const verifyFresh=async(_scope:any,record:any)=>{
        if(!await liveBilling(req,company))return false;
        const g=await resolveGrant(record);
        if(!g||g.connection_attempt_id!==record.connection_attempt_id||g.grant_id!==record.grant_id||g.taxpayer_id!==record.taxpayer_id)return false;
        const gateArgs={p_company:company,p_user:user,p_draft:record.draft_id,p_evidence:record.evidence_sha256,p_payload_hash:record.payload_sha256,p_attempt:record.connection_attempt_id};
        if(await rpc("erp_live_independent_gate",gateArgs)!==true)return false;
        const live=await rowFor(company);
        if(!live||live.attempt_id!==record.connection_attempt_id)return false;
        const checked=await (await checkDraft(req,user,company,live,record.draft_id)).json();
        return checked.status==="identity_checks_matched"&&checked.seller_status==="matched"&&checked.buyer_status==="reachable"&&await rpc("erp_live_independent_gate",gateArgs)===true&&await liveBilling(req,company);
      };
      const workflow=createLiveWorkflow({rpc,key,resolveGrant,verifyFresh,verifyRecovery:async(_scope:any,record:any)=>{
        // Recovery uses original grant; changed current invoice does not authorize a resend.
        const g=await resolveGrant(record);return !!g&&g.connection_attempt_id===record.connection_attempt_id&&g.grant_id===record.grant_id&&g.taxpayer_id===record.taxpayer_id;
      }});
      const scope={company,user};
      const result=d.action==="prepare_submission"?await workflow.prepare(scope,d.draft_id):d.action==="confirm_submission"?await workflow.confirm(scope,{confirmed:d.confirmed,validation_id:d.validation_id,payload_sha256:d.payload_sha256}):await workflow.recover(scope,d.submission_id);
      return Response.json({...result,company_id:company,environment:"live",send_enabled:result.status==="confirmation_required"},{headers:cors});
    }
    const tin=await companyTin(company),row=await rowFor(company),state=stateOf(row,tin);
    if(d.action==="status"){
      // Read-only release evidence. Never authorize a send from the setup screen.
      // Reuse the same environment and database flag as the submission workflow.
      let submissionReleaseEnabled=false;
      if(outgoingConfigured&&Deno.env.get("WAFEQ_LIVE_SUBMISSION_ENABLED")==="true"&&allowedScopedRpc("outgoing","erp_live_submission_release_enabled",{},company,user)){
        try {
          const release=await fetch(base+"/rest/v1/rpc/erp_live_submission_release_enabled",{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:"{}"});
          if(release.ok)submissionReleaseEnabled=await release.json()===true&&await liveBilling(req,company);
          else await release.body?.cancel();
        }catch{/* Unavailable evidence stays locked. */}
      }
      if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
      return json({environment:"live",configured,outgoing_configured:outgoingConfigured,identity_ready:tin!==null,state,mode:row?.requested_mode??"read_only",outgoing_permission:state==="authorized_outgoing",submission_release_enabled:submissionReleaseEnabled,provider_setup:{hosted_callback_ready:base.startsWith("https://"),oauth_credentials_ready:/^ocl_[A-Za-z0-9_-]+$/.test(clientId)&&!!clientSecret,api_key_ready:validLiveKey(key),onboarding_enabled:Deno.env.get("WAFEQ_LIVE_ONBOARDING_ENABLED")==="true",outgoing_onboarding_enabled:Deno.env.get("WAFEQ_LIVE_OUTGOING_ONBOARDING_ENABLED")==="true"}});
    }
    if(!configured)return json({error:"Live setup disabled"},409);
    if(!tin)return json({error:"Confirm the company TIN and VAT TRN in settings"},409);
    if(d.action==="check_draft"){
      if(!["authorized_read_only","authorized_outgoing"].includes(state)||!row)return json({status:"blocked",reason:"live_setup_required"});
      return await checkDraft(req,user,company,row,d.draft_id);
    }
    if(d.action==="probe"){
      if(!["authorized_read_only","authorized_outgoing"].includes(state)||!row)return json({api_status:"authorization_required"});
      const r=await fetch("https://api.wafeq.com/ae/v1/invoices?direction=outbound&limit=1&offset=0",{method:"GET",redirect:"error",signal:AbortSignal.timeout(15000),headers:{Authorization:"Api-Key "+key,"x-ae-taxpayer-id":row.taxpayer_id,"x-ae-grant-id":row.grant_id,Accept:"application/json"}});
      await r.body?.cancel();
      const fresh=await rowFor(company);
      if(!await requestAccess(req,user,company)||await companyTin(company)!==tin||fresh?.attempt_id!==row.attempt_id||fresh?.grant_id!==row.grant_id||fresh?.status!=="authorized")return json({api_status:"authorization_required"});
      if(r.status!==200)return json({api_status:[401,403,404].includes(r.status)?"rejected":"unavailable"});
      const identity=await companyIdentity(company);
      if(!await stillAuthorized(req,user,company,row,identity))return json({api_status:"authorization_required"});
      const seller=await registeredSeller(row,identity);
      if(!await stillAuthorized(req,user,company,row,identity))return json({api_status:"authorization_required"});
      return json({api_status:"verified_read_only",seller_status:seller});
    }
    if(!["not_connected","retry"].includes(state))return json({error:"Existing authorization or attempt. Review in Wafeq before changing."},409);
    const mode=d.action==="start_outgoing"?"outgoing":"read_only";
    if(mode==="outgoing"&&!outgoingConfigured)return json({error:"Outgoing authorization disabled"},409);
    const stateToken=b64(bytes(32)),verifier=b64(bytes(64)),attempt=crypto.randomUUID(),external="almaskan-live-"+attempt;
    const record={company_id:company,requested_mode:mode,approved_scopes:[],attempt_id:attempt,initiator:user,expected_tin:tin,external_id:external,state_hash:hex(await digest(stateToken)),pkce_verifier:verifier,status:"pending",expires_at:new Date(Date.now()+600000).toISOString(),taxpayer_id:null,grant_id:null,tin:null,updated_at:now()};
    if(!await requestAccess(req,user,company))return json({error:"Company access denied"},403);
    if(row){
      const changed=await db(TABLE,{attempt_id:"eq."+row.attempt_id,status:"eq."+row.status,updated_at:"eq."+row.updated_at},"PATCH",record);
      if(changed.length!==1)return json({error:"Authorization already started"},409);
    }else{await db(TABLE,{},"POST",record);}
    const url=new URL(AUTH);
    url.search=new URLSearchParams({response_type:"code",client_id:clientId,redirect_uri:callback,scope:scopesForMode(mode).join(" "),state:stateToken,code_challenge:b64(await digest(verifier)),code_challenge_method:"S256",grant_label:mode==="outgoing"?"Al Maskan ERP live outgoing invoices":"Al Maskan ERP live read-only",external_id:external,tin_hint:tin}).toString();
    return json({authorization_url:url.toString()});
  }catch{reportEdgeIncident("wafeq-live-connect","request","internal");return req.method==="GET"?page("Live authorization unavailable.",503):json({error:"Live setup unavailable"},503);}
});
