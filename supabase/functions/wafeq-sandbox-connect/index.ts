import {reconnectAllowed,providerAccess} from "./connection_status.mjs";
import {createConfiguredEdgeReporter,sandboxFailureReason} from "../_shared/edge_incident.mjs";
const reportEdgeIncident=createConfiguredEdgeReporter();
import { objectValue, parseTracking } from "./tracking.ts";
import { resolveSandboxCallback } from "./sandbox_callback.mjs";
import {createWafeqSandboxProvider} from "./wafeq_sandbox_provider.mjs";
import {createCustomerSandboxWorkflow} from "./customer_sandbox_workflow.mjs";
import { percentageFixtures } from "./percentage_fixtures.ts";
import { guideErpInvoice } from "./erp_invoice_preview.mjs";
import { syntheticErpDraft } from "./synthetic_erp_draft.mjs";
import { readContractTotal, nextContractStage } from "./contract_reconciliation.mjs";
import { readSubmissionReceipt, matchRecoveredDocument } from "./submission_recovery.mjs";
import { SandboxBackendFailure, backendFetch, backendJson, diagnostic } from "./backend_diagnostics.mjs";
// Sandbox-only OAuth authorization. No financial API or token persistence.
const AUTH="https://einvoicing.wafeq.com/sandbox/oauth/authorize";
const TOKEN="https://einvoicing.wafeq.com/sandbox/oauth/token";
const SCOPE="invoices:read";
const WRITE_SCOPE="invoices:read invoices:write";
const TABLE="erp_wafeq_sandbox_connections";
const base=Deno.env.get("SUPABASE_URL")??"";
const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
const clientId=Deno.env.get("WAFEQ_SANDBOX_CLIENT_ID")??"";
const clientSecret=Deno.env.get("WAFEQ_SANDBOX_CLIENT_SECRET")??"";
const callbackConfig=resolveSandboxCallback(base,Deno.env.get("WAFEQ_SANDBOX_CALLBACK_URL")??"");
const callback=callbackConfig?.url??"";
const configured=/^ocl_[A-Za-z0-9_-]+$/.test(clientId)&&clientSecret.length>0&&callbackConfig!==null&&service.length>0;
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization,apikey,content-type,x-client-info","Access-Control-Allow-Methods":"POST,OPTIONS","Cache-Control":"no-store","Referrer-Policy":"no-referrer"};
const json=(body:unknown,status=200)=>Response.json(body,{status,headers:cors});
const page=(message:string,status=200)=>new Response(message,{status,headers:{"Content-Type":"text/plain; charset=utf-8","Cache-Control":"no-store","Referrer-Policy":"no-referrer","X-Content-Type-Options":"nosniff"}});
const bytes=(n:number)=>crypto.getRandomValues(new Uint8Array(n));
const b64=(data:Uint8Array)=>btoa(String.fromCharCode(...data)).replaceAll("+","-").replaceAll("/","_").replace(/=+$/,"");
const digest=async(s:string)=>new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s)));
const hex=(data:Uint8Array)=>Array.from(data,x=>x.toString(16).padStart(2,"0")).join("");
const now=()=>new Date().toISOString();
type Row={company_id:number;attempt_id:string;initiator:string;state_hash:string|null;pkce_verifier:string|null;external_id:string;status:string;expires_at:string;taxpayer_id:string|null;grant_id:string|null;tin:string|null;approved_scopes:string[];requested_scopes?:string[];upgrade_attempt_id:string|null;upgrade_initiator:string|null;upgrade_state_hash:string|null;upgrade_verifier:string|null;upgrade_expires_at:string|null;upgrade_status:string|null};
function params(filters:Record<string,string>){return new URLSearchParams(filters).toString();}
async function rest(table:string,filters:Record<string,string>,method="GET",body?:unknown){
  const stage="rest_"+table;
  const response=await backendFetch(stage,base+"/rest/v1/"+table+"?"+params(filters),{method,redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json",Prefer:"return=representation"},...(body===undefined?{}:{body:JSON.stringify(body)})});
  const data=await backendJson(stage,response);
  if(!Array.isArray(data))throw new SandboxBackendFailure(stage,"invalid_response",response.status);
  return data;
}
async function activeAccess(user:string,company:number){
  const members=await rest("erp_members",{select:"user_id",user_id:"eq."+user,active:"eq.true",role:"eq.admin",limit:"1"});
  if(members.length!==1)return false;
  const access=await rest("erp_company_access",{select:"company_id",user_id:"eq."+user,company_id:"eq."+company,limit:"1"});
  return access.length===1;
}
// Require a current authenticated session for user-initiated requests.
async function requestAccess(req:Request,company:number){
  const authorization=req.headers.get("Authorization")??"";
  const publicKey=Deno.env.get("SUPABASE_ANON_KEY")??"";
  if(!publicKey||!/^Bearer [^ ]+$/.test(authorization)||!Number.isSafeInteger(company)||company<=0||company>999999999)return false;
  try{
    const response=await fetch(base+"/rest/v1/rpc/erp_current_live_admin_session",{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:publicKey,Authorization:authorization,"Content-Type":"application/json"},body:JSON.stringify({p_company:company})});
    if(!response.ok){await response.body?.cancel();return false;}
    return await response.json()===true;
  }catch{return false;}
}
async function caller(req:Request){
  const auth=req.headers.get("Authorization")??"";
  if(!/^Bearer [^ ]+$/.test(auth))return null;
  if(!base||!service)throw new SandboxBackendFailure("server_config","missing_config");
  const response=await backendFetch("auth_user",base+"/auth/v1/user",{redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:auth}});
  if(response.status===401||response.status===403){await response.body?.cancel();return null;}
  const user=await backendJson("auth_user",response);
  return typeof user?.id==="string"&&/^[0-9a-f-]{36}$/.test(user.id)?user.id:null;
}
async function getRow(company:number):Promise<Row|undefined>{
  return (await rest(TABLE,{select:"*",company_id:"eq."+company,limit:"1"}))[0];
}
function stateOf(row:Row|undefined){
  if(!row)return "not_connected";
  if(row.status==="authorized")return "authorized";
  if(row.status==="failed"||Date.parse(row.expires_at)<=Date.now())return "retry";
  return row.status;
}
async function finish(row:Row,body:Record<string,unknown>){
  return await rest(TABLE,{attempt_id:"eq."+row.attempt_id,status:"eq.exchanging",expires_at:"gt."+now()},"PATCH",{...body,updated_at:now()});
}
async function fail(row:Row){try{await finish(row,{status:"failed"});}catch{/* No sensitive error data emitted. */}}
// Permission upgrades preserve the current authorization until a successful,
// identity-bound exchange. Same external ID replaces the old grant at Wafeq.
function upgradeState(row:Row|undefined){
  if(!row?.upgrade_status)return "none";
  if(row.upgrade_status==="failed"||!row.upgrade_expires_at||Date.parse(row.upgrade_expires_at)<=Date.now())return "retry";
  return row.upgrade_status;
}
// Only disclose timing and ownership. The original URL stays with the initiating client.
function approvalWindow(expires:string,own:boolean){
  return {authorization_expires_at:expires,server_time:now(),own_attempt:own};
}
function pendingWindow(row:Row|undefined,user:string){
  if(!row)return {};
  if(["pending","exchanging"].includes(stateOf(row)))return approvalWindow(row.expires_at,row.initiator===user);
  if(row.status==="authorized"&&row.upgrade_expires_at&&["pending","exchanging"].includes(upgradeState(row))){
    return approvalWindow(row.upgrade_expires_at,row.upgrade_initiator===user);
  }
  return {};
}
const clearUpgrade={upgrade_attempt_id:null,upgrade_initiator:null,upgrade_state_hash:null,upgrade_verifier:null,upgrade_expires_at:null,upgrade_status:null};
function grantedScopes(token:Record<string,unknown>){
  if(typeof token.scope!=="string")return [];
  return [...new Set(token.scope.trim().split(/\s+/).filter(Boolean))];
}
async function upgradeCallback(row:Row,hash:string,query:URLSearchParams){
  const claimed=await rest(TABLE,{attempt_id:"eq."+row.attempt_id,upgrade_attempt_id:"eq."+row.upgrade_attempt_id,upgrade_state_hash:"eq."+hash,upgrade_status:"eq.pending",upgrade_expires_at:"gt."+now(),status:"eq.authorized"},"PATCH",{upgrade_status:"exchanging",upgrade_state_hash:null,upgrade_verifier:null,updated_at:now()});
  if(claimed.length!==1)return page("This request was already used. Return to InfitBooks and select Refresh connection to check its status.",400);
  const filters={attempt_id:"eq."+row.attempt_id,upgrade_attempt_id:"eq."+row.upgrade_attempt_id,upgrade_status:"eq.exchanging",upgrade_expires_at:"gt."+now(),status:"eq.authorized"};
  const failUpgrade=async()=>{try{await rest(TABLE,filters,"PATCH",{upgrade_status:"failed",updated_at:now()});}catch{/* Do not expose credentials. */}};
  try{
    const codes=query.getAll("code");
    if(query.has("error")||codes.length!==1||!codes[0]||codes[0].length>4096||!row.upgrade_initiator||!row.upgrade_verifier||!await activeAccess(row.upgrade_initiator,row.company_id)){
      await failUpgrade();return page("Permission approval declined or expired. Return to ERP.",400);
    }
    const response=await fetch(TOKEN,{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{"Content-Type":"application/x-www-form-urlencoded",Accept:"application/json"},body:new URLSearchParams({grant_type:"authorization_code",client_id:clientId,client_secret:clientSecret,code:codes[0],redirect_uri:callback,code_verifier:row.upgrade_verifier})});
    if(!response.ok){await response.body?.cancel();await failUpgrade();return page("Permission approval failed. Return to ERP and retry.",400);}
    const token=await response.json();
    const scopes=grantedScopes(token);
    if(typeof token.access_token!=="string"||!token.access_token.startsWith("wat_test_")||token.external_id!==row.external_id||token.taxpayer_id!==row.taxpayer_id||String(token.tin)!==row.tin||!/^tgr_[A-Za-z0-9_-]+$/.test(String(token.grant_id??""))||scopes.length!==2||!scopes.includes("invoices:read")||!scopes.includes("invoices:write")||!await activeAccess(row.upgrade_initiator,row.company_id)){
      await failUpgrade();return page("Permission or taxpayer identity mismatch. Return to ERP. Review the grant in Wafeq before retrying.",400);
    }
    const saved=await rest(TABLE,filters,"PATCH",{grant_id:token.grant_id,approved_scopes:["invoices:read","invoices:write"],...clearUpgrade,updated_at:now()});
    if(saved.length!==1)return page("Permission approval expired. Return to ERP and review the connection.",400);
    return page("Sandbox invoice permissions approved. Return to InfitBooks. If approval still shows as pending, select Refresh connection. No invoice was submitted.");
  }catch{await failUpgrade();return page("Permission approval failed. Return to ERP and retry.",400);}
}
async function startUpgrade(row:Row|undefined,user:string){
  if(!configured||!row||row.status!=="authorized"||!row.tin||!row.taxpayer_id||!row.grant_id)return json({error:"Sandbox authorization required"},409);
  if(row.approved_scopes.includes("invoices:write"))return json({error:"Invoice permissions already approved"},409);
  if(["pending","exchanging"].includes(upgradeState(row)))return json({error:"Approval already in progress"},409);
  const state=b64(bytes(32)),verifier=b64(bytes(64)),attempt=crypto.randomUUID();
  const expires=new Date(Date.now()+600000).toISOString();
  // Compare the previous attempt ID, including null, to prevent racing starts.
  const changed=await rest(TABLE,{attempt_id:"eq."+row.attempt_id,status:"eq.authorized",grant_id:"eq."+row.grant_id,upgrade_attempt_id:row.upgrade_attempt_id?"eq."+row.upgrade_attempt_id:"is.null"},"PATCH",{
    upgrade_attempt_id:attempt,upgrade_initiator:user,upgrade_state_hash:hex(await digest(state)),upgrade_verifier:verifier,upgrade_expires_at:expires,upgrade_status:"pending",updated_at:now()
  });
  if(changed.length!==1)return json({error:"Another approval attempt started"},409);
  const url=new URL(AUTH);
  url.search=new URLSearchParams({response_type:"code",client_id:clientId,redirect_uri:callback,scope:WRITE_SCOPE,state,code_challenge:b64(await digest(verifier)),code_challenge_method:"S256",grant_label:"InfitBooks Sandbox",external_id:row.external_id,tin_hint:row.tin}).toString();
  return json({authorization_url:url.toString(),...approvalWindow(expires,true)});
}
const SAMPLES="erp_wafeq_sandbox_samples";
type Sample={company_id:number;connection_attempt_id:string;taxpayer_id:string;grant_id:string;invoice_number:string;idempotency_key:string;payload:string;status:string;document_id:string|null;submission_status:string|null;delivery_status:string|null;tdd_status:string|null;sandbox_tax_response:string|null;provider_document_status:string|null;http_status:number|null;validated_at:string;updated_at:string};
async function getSample(company:number):Promise<Sample|undefined>{
  return (await rest(SAMPLES,{select:"*",company_id:"eq."+company,limit:"1"}))[0];
}
function matchesSample(row:Row|undefined,sample:Sample|undefined):boolean{
  return !!row&&!!sample&&row.status==="authorized"&&row.company_id===sample.company_id&&row.attempt_id===sample.connection_attempt_id&&row.taxpayer_id===sample.taxpayer_id&&row.grant_id===sample.grant_id;
}
function publicSample(row:Row|undefined,sample:Sample|undefined){
  if(!sample)return null;
  if(!matchesSample(row,sample))return {status:"connection_changed"};
  return {status:sample.status,invoice_number:sample.invoice_number,document_id:sample.document_id,submission_status:sample.submission_status,delivery_status:sample.delivery_status,tdd_status:sample.tdd_status,sandbox_tax_response:sample.sandbox_tax_response,provider_document_status:sample.provider_document_status,http_status:sample.http_status,validated_at:sample.validated_at,updated_at:sample.updated_at};
}
function validationFromSaved(row:Row,sample:Sample){
  if(!matchesSample(row,sample))return {validation_status:"permission_required",sample:publicSample(row,sample)};
  return {validation_status:"validated",invoice_number:sample.invoice_number,route:"delivery",document_type:"380",errors:[],warnings:[],checked_at:sample.validated_at,sample:publicSample(row,sample)};
}
function sandboxKey(){const key=Deno.env.get("WAFEQ_SANDBOX_API_KEY")??"";return /^pk_test_[A-Za-z0-9_-]+$/.test(key)?key:null;}
function permitted(row:Row|undefined):row is Row{
  return !!row&&row.status==="authorized"&&!!row.taxpayer_id&&!!row.grant_id&&row.approved_scopes.includes("invoices:write")&&!["pending","exchanging"].includes(upgradeState(row));
}
function providerHeaders(row:Row,key:string){
  return {Authorization:"Api-Key "+key,"x-ae-taxpayer-id":row.taxpayer_id!,"x-ae-grant-id":row.grant_id!,Accept:"application/json","Content-Type":"application/json"};
}
async function sendSample(row:Row|undefined,user:string,company:number){
  if(!permitted(row))return {operation_status:"permission_required"};
  const key=sandboxKey();
  if(!key)return {operation_status:"setup_required"};
  const sample=await getSample(company);
  if(!sample||!matchesSample(row,sample))return {operation_status:"validation_required"};
  if(sample.status!=="validated")return {operation_status:"already_reserved",sample:publicSample(row,sample)};
  // Only the stored, server-generated, validated sample is eligible.
  // Compare its connection and status atomically; one reservation per company.
  const filter={company_id:"eq."+company,connection_attempt_id:"eq."+row.attempt_id,grant_id:"eq."+row.grant_id,invoice_number:"eq."+sample.invoice_number,status:"eq.validated"};
  if(!await activeAccess(user,company)||!matchesSample(await getRow(company),sample))return {operation_status:"permission_required"};
  const claimed=await rest(SAMPLES,filter,"PATCH",{status:"submitting",updated_at:now()});
  if(claimed.length!==1)return {operation_status:"already_reserved",sample:publicSample(row,await getSample(company))};
  const reserved={...filter,status:"eq.submitting"};
  const review=async(http:number|null)=>{
    // An ambiguous outcome is deliberately not retried or assigned a new key.
    await rest(SAMPLES,reserved,"PATCH",{status:"needs_review",http_status:http,updated_at:now()});
    return {operation_status:"review_required",sample:publicSample(row,await getSample(company))};
  };
  try{
    if(!await activeAccess(user,company)||!matchesSample(await getRow(company),sample))return await review(null);
    const response=await fetch("https://api.wafeq.com/ae/v1/invoices",{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{...providerHeaders(row,key),"Idempotency-Key":sample.idempotency_key,Prefer:"respond-async"},body:sample.payload});
    if(![200,202].includes(response.status)){await response.body?.cancel();return await review(response.status);}
    const result=await response.json();
    const accepted=(response.status===202&&["queued","reporting_only"].includes(result.status))||(response.status===200&&["delivered","failed"].includes(result.status));
    if(!accepted||typeof result.document_id!=="string"||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(result.document_id))return await review(response.status);
    const updated=await rest(SAMPLES,reserved,"PATCH",{status:"accepted",document_id:result.document_id,submission_status:result.status,http_status:response.status,updated_at:now()});
    if(updated.length!==1)return {operation_status:"review_required"};
    if(!await activeAccess(user,company))return {operation_status:"access_denied"};
    return {operation_status:"accepted",sample:publicSample(await getRow(company),updated[0])};
  }catch{
    // If persistence fails after remote acceptance the durable reservation still
    // prevents any resend. The operator must reconcile with the sandbox portal.
    try{return await review(null);}catch{return {operation_status:"review_required"};}
  }
}
async function trackSample(row:Row|undefined,user:string,company:number){
  if(!permitted(row))return {operation_status:"permission_required"};
  const key=sandboxKey(),sample=await getSample(company);
  if(!key)return {operation_status:"setup_required"};
  if(!sample||!matchesSample(row,sample)||sample.status!=="accepted"||!sample.document_id)return {operation_status:"review_required"};
  const unavailable=(reason:string,http?:number)=>({operation_status:"tracking_unavailable",tracking_reason:reason,...(http===undefined?{}:{tracking_http_status:http}),sample:publicSample(row,sample)});
  let stage="provider_request_failed";
  try{
    const response=await fetch("https://api.wafeq.com/ae/v1/invoices/"+encodeURIComponent(sample.document_id),{method:"GET",redirect:"error",signal:AbortSignal.timeout(15000),headers:providerHeaders(row,key)});
    let parsed:ReturnType<typeof parseTracking>={reason:"document_lookup_failed"};
    if(response.status===200){
      stage="invalid_provider_json";
      parsed=parseTracking(await response.json(),sample);
    }else{
      await response.body?.cancel();
      if(response.status!==404)return unavailable("provider_http_error",response.status);
    }
    if(parsed.reason==="identity_mismatch")return unavailable(parsed.reason,response.status);
    // If detail is incomplete or temporarily missing, search a bounded outbound
    // page. Only an exact provider document ID can be selected.
    if(parsed.reason!==null){
      stage="list_lookup_failed";
      const list=await fetch("https://api.wafeq.com/ae/v1/invoices?direction=outbound&limit=50&offset=0",{method:"GET",redirect:"error",signal:AbortSignal.timeout(15000),headers:providerHeaders(row,key)});
      if(list.status===200){
        const raw=await list.json(),obj=objectValue(raw),nested=objectValue(obj?.data);
        const candidates=Array.isArray(raw)?raw:[obj?.items,obj?.invoices,obj?.results,obj?.data,nested?.items,nested?.invoices,nested?.results].find(Array.isArray);
        if(Array.isArray(candidates)){
          const matches=candidates.filter(v=>{
            const entry=objectValue(v);
            return entry!==null&&[entry.document_id,entry.id,entry.invoice_id].includes(sample.document_id);
          });
          if(matches.length===1){
            const fallback=parseTracking(matches[0],sample,true);
            if(fallback.reason==="identity_mismatch")return unavailable(fallback.reason,list.status);
            if(fallback.reason===null)parsed=fallback;
          }
          else if(matches.length>1)return unavailable("duplicate_document_match",list.status);
        }
      }else{await list.body?.cancel();if(parsed.reason!==null)return unavailable("list_http_error",list.status);}
    }
    if(parsed.reason!==null||typeof parsed.delivery_status!=="string")return unavailable(parsed.reason??"delivery_status_missing_or_unknown",response.status);
    stage="authorization_recheck_failed";
    if(!await activeAccess(user,company)||!matchesSample(await getRow(company),sample))return {operation_status:"permission_required"};
    stage="status_save_failed";
    const changed=await rest(SAMPLES,{company_id:"eq."+company,invoice_number:"eq."+sample.invoice_number,document_id:"eq."+sample.document_id,status:"eq.accepted",updated_at:"eq."+sample.updated_at},"PATCH",{delivery_status:parsed.delivery_status,tdd_status:parsed.tdd_status??null,sandbox_tax_response:parsed.sandbox_tax_response??null,provider_document_status:parsed.provider_document_status??null,updated_at:now()});
    const current=changed[0]??await getSample(company);
    if(!current||!matchesSample(row,current))return {operation_status:"permission_required"};
    return {operation_status:"tracked",...(current.tdd_status===null&&current.sandbox_tax_response!=="reported"?{tracking_reason:parsed.tax_reason??"tax_status_not_returned",...(parsed.observed_tax_status?{observed_tax_status:parsed.observed_tax_status}:{})}:{}),sample:publicSample(row,current)};
  }catch{return unavailable(stage);}
}
// Fixed synthetic sample. No caller-supplied payload and no ERP invoice lookup.
// Validation persists only the isolated test sample, never a financial record.
async function validateSample(row:Row|undefined,user:string,company:number){
  if(!row||row.status!=="authorized"||!row.taxpayer_id||!row.grant_id||!row.approved_scopes.includes("invoices:write")||["pending","exchanging"].includes(upgradeState(row)))return {validation_status:"permission_required"};
  const key=Deno.env.get("WAFEQ_SANDBOX_API_KEY")??"";
  if(!/^pk_test_[A-Za-z0-9_-]+$/.test(key))return {validation_status:"setup_required"};
  const saved=await getSample(company);
  if(saved)return validationFromSaved(row,saved);
  const id="ERP-TEST-"+crypto.randomUUID();
  const issue=new Date(Date.now()+4*3600000).toISOString().slice(0,10);
  const due=new Date(Date.now()+4*3600000+30*86400000).toISOString().slice(0,10);
  const buyerTin=row.tin==="1999200000"?"1999200001":"1999200000";
  const body={invoice_number:id,issue_date:issue,due_date:due,source_id:id,currency:"AED",customer:{id:"0235:"+buyerTin,name:"Synthetic ERP Test Buyer",vat_number:buyerTin+"00003",legal_registration:{type:"TL",id:"TEST-10001",authority:"Dubai Economy and Tourism"},address:{street:"Test Street 1",city:"Dubai",country:"AE",country_subentity:"DXB"}},line_items:[{description:"Synthetic gypsum installation test",quantity:1,unit_price:1000,tax_category:"S",tax_percent:5}]};
  try{
    const response=await fetch("https://api.wafeq.com/ae/v1/invoices/validate",{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{Authorization:"Api-Key "+key,"x-ae-taxpayer-id":row.taxpayer_id,"x-ae-grant-id":row.grant_id,Accept:"application/json","Content-Type":"application/json"},body:JSON.stringify(body)});
    if(response.status!==200){await response.body?.cancel();return {validation_status:[401,403,404].includes(response.status)?"access_rejected":response.status===422?"request_rejected":"unavailable",http_status:response.status};}
    const result=await response.json();
    if(!await activeAccess(user,company))return {validation_status:"access_rejected"};
    const current=await getRow(company);
    if(current?.attempt_id!==row.attempt_id||current.grant_id!==row.grant_id||current.status!=="authorized")return {validation_status:"permission_required"};
    if(result.invoice_id!==id||typeof result.valid!=="boolean"||!Array.isArray(result.errors)||!Array.isArray(result.warnings))return {validation_status:"unavailable"};
    const codes=(items:unknown[])=>items.slice(0,20).map(item=>typeof item==="object"&&item!==null&&"code" in item&&typeof item.code==="string"&&/^[A-Za-z0-9:_-]{1,100}$/.test(item.code)?item.code:"unknown");
    const errors=codes(result.errors),warnings=codes(result.warnings);
    const complete=!warnings.some(code=>["SCH-002","SCH-003","UBL-003","smp_unavailable","unknown"].includes(code));
    const route=["delivery","reporting_only","undeliverable","unconfirmed"].includes(result.route)?result.route:"unconfirmed";
    const valid=result.valid&&errors.length===0&&complete&&route==="delivery"&&result.invoice_type_code==="380";
    if(valid){
      // Freeze the exact JSON body and idempotency key before enabling send.
      try{
        const inserted=await rest(SAMPLES,{},"POST",{company_id:company,connection_attempt_id:row.attempt_id,taxpayer_id:row.taxpayer_id,grant_id:row.grant_id,invoice_number:id,idempotency_key:id,payload:JSON.stringify(body),status:"validated"});
        if(inserted.length!==1)throw new Error("sample not persisted");
        return validationFromSaved(row,inserted[0]);
      }catch{
        const prior=await getSample(company);
        if(prior)return validationFromSaved(row,prior);
        return {validation_status:"unavailable"};
      }
    }
    return {validation_status:result.valid?"review_required":"invalid",invoice_number:id,route,document_type:result.invoice_type_code==="380"?"380":result.invoice_type_code==="480"?"480":"unknown",errors,warnings,checked_at:now()};
  }catch{return {validation_status:"unavailable"};}
}
// Validation-only contract fixtures. Does not reserve, save or send invoices.
// Existing authorization checks and sandbox API-key guard remain mandatory.
async function validatePercentageFixtures(row:Row|undefined,user:string,company:number){
  if(!permitted(row)||!row.tin)return {fixture_status:"permission_required"};
  const key=sandboxKey();
  if(!key)return {fixture_status:"setup_required"};
  const currentGrant=async()=>{
    if(!await activeAccess(user,company))return false;
    const latest=await getRow(company);
    return permitted(latest)&&latest.attempt_id===row.attempt_id&&latest.grant_id===row.grant_id&&latest.taxpayer_id===row.taxpayer_id;
  };
  const cases=percentageFixtures(row.tin,crypto.randomUUID(),Date.now());
  const results:Record<string,unknown>[]=[];
  const codes=(items:unknown[])=>items.slice(0,20).map(item=>typeof item==="object"&&item!==null&&"code" in item&&typeof item.code==="string"&&/^[A-Za-z0-9:_-]{1,100}$/.test(item.code)?item.code:"unknown");
  for(const fixture of cases){
    if(!fixture.mapped.ok){results.push({stage:fixture.stage,status:"mapping_failed",code:fixture.mapped.code});continue;}
    const expected=fixture.mapped.expected;
    if(!await currentGrant())return {fixture_status:"permission_required"};
    try{
      const response=await fetch("https://api.wafeq.com/ae/v1/invoices/validate",{method:"POST",redirect:"error",signal:AbortSignal.timeout(12000),headers:providerHeaders(row,key),body:JSON.stringify(fixture.mapped.payload)});
      if(response.status!==200){
        await response.body?.cancel();
        results.push({stage:fixture.stage,status:"request_rejected",expected,http_status:response.status});continue;
      }
      const result=await response.json();
      if(result.invoice_id!==fixture.number||typeof result.valid!=="boolean"||!Array.isArray(result.errors)||!Array.isArray(result.warnings)){
        results.push({stage:fixture.stage,status:"unexpected_response",expected});continue;
      }
      const errors=codes(result.errors),warnings=codes(result.warnings);
      const route=["delivery","reporting_only","undeliverable","unconfirmed"].includes(result.route)?result.route:"unconfirmed";
      const passed=result.valid&&result.errors.length===0&&result.warnings.length===0&&result.invoice_type_code==="380"&&route==="delivery"&&result.effective_recipient_id===fixture.mapped.payload.customer.id;
      results.push({stage:fixture.stage,status:passed?"validated":result.valid?"review_required":"invalid",expected,route,document_type:result.invoice_type_code==="380"?"380":result.invoice_type_code==="480"?"480":"unknown",errors,warnings,http_status:200});
    }catch{results.push({stage:fixture.stage,status:"unavailable",expected});}
  }
  if(!await currentGrant())return {fixture_status:"permission_required"};
  return {fixture_status:results.length===3&&results.every(r=>r.status==="validated")?"validated":"review_required",results,checked_at:now(),provider_totals_verified:false};
}
// Independent synthetic batch. At most three documents per company.
const CONTRACT="erp_wafeq_contract_samples";
type ContractSample=Sample&{batch_id:string;stage:string;net_fils:number;vat_fils:number;total_fils:number;observed_total_fils:number|null;amount_status:string;xml_status:string;xml_checked_at:string|null;xml_sha256:string|null;xml_result:Record<string,unknown>|null};
async function contractRows(company:number):Promise<ContractSample[]>{
  return await rest(CONTRACT,{select:"*",company_id:"eq."+company,limit:"4"});
}
function contractPublic(row:Row|undefined,rows:ContractSample[]){
  if(rows.length===0)return {state:"not_prepared",rows:[],next_stage:null};
  if(rows.length!==3||!rows.every(s=>matchesSample(row,s))||new Set(rows.map(s=>s.batch_id)).size!==1)return {state:"review_required",rows:[],next_stage:null};
  return {state:"prepared",next_stage:nextContractStage(rows),rows:["advance","progress","final"].map(stage=>rows.find(s=>s.stage===stage)).filter(s=>s!=null).map(s=>({...publicSample(row,s),stage:s!.stage,net_fils:s!.net_fils,vat_fils:s!.vat_fils,total_fils:s!.total_fils,observed_total_fils:s!.observed_total_fils,amount_status:s!.amount_status,xml_status:s!.xml_status,xml_checked_at:s!.xml_checked_at,xml_sha256:s!.xml_sha256,xml_result:s!.xml_result}))};
}
async function contractGrant(row:Row,user:string,company:number){
  if(!await activeAccess(user,company))return false;
  const current=await getRow(company);
  return permitted(current)&&current.attempt_id===row.attempt_id&&current.grant_id===row.grant_id&&current.taxpayer_id===row.taxpayer_id;
}
// Fetch only the registered sandbox document. Signed URL downloads never
// receive the ASP key or grant headers; do not follow arbitrary redirects.
type DownloadResult={ok:true;xml:string;sha256:string}|{ok:false;reason:string;http_status?:number;redirect_host?:string};
async function downloadContractXml(row:Row,key:string,documentId:string):Promise<DownloadResult>{
  if(!/^inv_[A-Za-z0-9_-]{1,100}$/.test(documentId))return {ok:false,reason:"invalid_document_id"};
  try{
    let response=await fetch("https://api.wafeq.com/ae/v1/invoices/"+encodeURIComponent(documentId)+"/xml",{
      method:"GET",redirect:"manual",signal:AbortSignal.timeout(12000),
      headers:{...providerHeaders(row,key),Accept:"application/xml, text/xml, application/octet-stream"},
    });
    if([301,302,303,307,308].includes(response.status)){
      const location=response.headers.get("location");
      await response.body?.cancel();
      if(!location)return {ok:false,reason:"missing_download_location"};
      let destination:URL;
      try{destination=new URL(location,"https://api.wafeq.com");}catch{return {ok:false,reason:"invalid_download_location"};}
      const host=destination.hostname.toLowerCase();
      const approved=(Deno.env.get("WAFEQ_SANDBOX_XML_DOWNLOAD_HOST")??"").trim().toLowerCase();
      if(destination.protocol!=="https:"||destination.username||destination.password||destination.port||!/^([a-z0-9-]+\.)+[a-z][a-z0-9-]*$/.test(host))return {ok:false,reason:"unsafe_download_location"};
      if(host!=="api.wafeq.com"&&(!approved||host!==approved))return {ok:false,reason:"redirect_host_review",redirect_host:host};
      response=await fetch(destination,{method:"GET",redirect:"error",signal:AbortSignal.timeout(12000),headers:{Accept:"application/xml, text/xml, application/octet-stream"}});
    }
    if(response.status!==200){await response.body?.cancel();return {ok:false,reason:"xml_download_rejected",http_status:response.status};}
    if(!response.body)return {ok:false,reason:"empty_xml"};
    const limit=262144;
    if(Number(response.headers.get("content-length")??0)>limit){await response.body.cancel();return {ok:false,reason:"xml_too_large"};}
    const reader=response.body.getReader(),chunks:Uint8Array[]=[];
    let size=0;
    try{
      while(true){
        const chunk=await reader.read();
        if(chunk.done)break;
        size+=chunk.value.byteLength;
        if(size>limit){await reader.cancel();return {ok:false,reason:"xml_too_large"};}
        chunks.push(chunk.value);
      }
    }finally{reader.releaseLock();}
    if(size===0)return {ok:false,reason:"empty_xml"};
    const bytes=new Uint8Array(size);
    let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}
    const xml=new TextDecoder("utf-8",{fatal:true}).decode(bytes);
    if(!xml.trimStart().startsWith("<")||/<!\s*(?:DOCTYPE|ENTITY)/i.test(xml))return {ok:false,reason:"invalid_or_unsafe_xml"};
    return {ok:true,xml,sha256:hex(new Uint8Array(await crypto.subtle.digest("SHA-256",bytes)))};
  }catch{return {ok:false,reason:"xml_download_unavailable"};}
}
async function verifyContractXml(row:Row,user:string,company:number,s:ContractSample|ErpTest){
  if(s.status!=="accepted"||!s.document_id||(["matched","mismatch"].includes(s.xml_status)&&s.xml_result?.verifier_version===2))return;
  if(!await contractGrant(row,user,company))return;
  const key=sandboxKey();if(!key)return;
  const downloaded=await downloadContractXml(row,key,s.document_id);
  let evidence:Record<string,unknown>,sha:string|null=null;
  if(!downloaded.ok){
    evidence={status:"unavailable",reason:downloaded.reason,...(downloaded.http_status?{http_status:downloaded.http_status}:{}),...(downloaded.redirect_host?{redirect_host:downloaded.redirect_host}:{})};
  }else{
    sha=downloaded.sha256;
    const payload=JSON.parse(s.payload);
    const buyer=payload.customer?.id;
    if(typeof buyer!=="string"||!/^0235:1[0-9]{9}$/.test(buyer)||!row.tin||payload.invoice_number!==s.invoice_number){
      evidence={status:"unavailable",reason:"invalid_saved_fixture"};
    }else{
      const expected={invoice_number:s.invoice_number,issue_date:payload.issue_date,seller_tin:row.tin,seller_trn:row.tin+"00003",buyer_tin:buyer.slice(5),buyer_trn:payload.customer.vat_number,net_fils:s.net_fils,vat_fils:s.vat_fils,total_fils:s.total_fils,preceding_invoices:payload.preceding_invoices??[]};
      try{
        const response=await fetch(base+"/rest/v1/rpc/erp_verify_wafeq_contract_xml",{method:"POST",redirect:"error",signal:AbortSignal.timeout(12000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_xml:downloaded.xml,p_expected:expected})});
        if(!response.ok){await response.body?.cancel();throw Error("verification failed");}
        const v=await response.json();
        if(!v||!["matched","mismatch","unavailable"].includes(v.status))throw Error("invalid verification response");
        // Only bounded verification metadata returned by the internal verifier.
        evidence=v;
      }catch{evidence={status:"unavailable",reason:"xml_verifier_unavailable"};}
    }
  }
  if(!await contractGrant(row,user,company))return;
  if(s.xml_sha256&&sha!==s.xml_sha256){return;}
  if(["matched","mismatch"].includes(s.xml_status)&&evidence.status==="unavailable"){return;}
  evidence={...evidence,verifier_version:2};
  const common={company_id:"eq."+company,grant_id:"eq."+row.grant_id,document_id:"eq."+s.document_id,status:"eq.accepted",updated_at:"eq."+s.updated_at};
  const isContract="stage" in s;
  const filters=isContract?{...common,stage:"eq."+s.stage,batch_id:"eq."+s.batch_id}:{...common,source_id:"eq."+s.source_id,connection_attempt_id:"eq."+row.attempt_id};
  await rest(isContract?CONTRACT:ERP_TEST,filters,"PATCH",{xml_status:evidence.status,xml_checked_at:now(),xml_sha256:sha,xml_result:evidence,updated_at:now()});
}
async function contractOperation(row:Row|undefined,user:string,company:number,action:string){
  if(!permitted(row)||!row.tin)return {operation_status:"permission_required"};
  const key=sandboxKey();
  if(!key)return {operation_status:"setup_required"};
  const result=async(operation_status:string)=>{
    if(!await activeAccess(user,company))return {operation_status:"access_denied"};
    return {operation_status,contract:contractPublic(await getRow(company),await contractRows(company))};
  };
  if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
  const rows=await contractRows(company);
  if(action==="prepare_contract"){
    if(rows.length)return await result("already_prepared");
    const batch=crypto.randomUUID();
    const fixtures=percentageFixtures(row.tin,batch,Date.now());
    const records=[];
    for(const fixture of fixtures){
      if(!fixture.mapped.ok)return {operation_status:"mapping_failed"};
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      const payload=JSON.stringify(fixture.mapped.payload);
      try{
        const response=await fetch("https://api.wafeq.com/ae/v1/invoices/validate",{method:"POST",redirect:"error",signal:AbortSignal.timeout(12000),headers:providerHeaders(row,key),body:payload});
        if(response.status!==200){await response.body?.cancel();return {operation_status:"validation_failed",stage:fixture.stage,http_status:response.status};}
        const v=await response.json();
        if(v.invoice_id!==fixture.number||v.valid!==true||!Array.isArray(v.errors)||v.errors.length!==0||!Array.isArray(v.warnings)||v.warnings.length!==0||v.invoice_type_code!=="380"||v.route!=="delivery"||v.effective_recipient_id!==fixture.mapped.payload.customer.id)return {operation_status:"validation_failed",stage:fixture.stage,http_status:200};
        const expected=fixture.mapped.expected;
        records.push({company_id:company,connection_attempt_id:row.attempt_id,taxpayer_id:row.taxpayer_id,grant_id:row.grant_id,batch_id:batch,stage:fixture.stage,invoice_number:fixture.number,idempotency_key:fixture.number,payload,net_fils:expected.net_fils,vat_fils:expected.vat_fils,total_fils:expected.total_fils,status:"validated"});
      }catch{return {operation_status:"validation_unavailable",stage:fixture.stage};}
    }
    if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
    // Single multi-row INSERT: the complete batch commits together.
    try{await rest(CONTRACT,{},"POST",records);}catch{return await result("review_required");}
    return await result("prepared");
  }
  if(rows.length!==3||!rows.every(s=>matchesSample(row,s))||new Set(rows.map(s=>s.batch_id)).size!==1)return await result("review_required");
  if(action==="verify_contract_xml"){
    await Promise.all(rows.map(async s=>{try{await verifyContractXml(row,user,company,s);}catch{/* Retain prior evidence; retry only the read. */}}));
    return await result("xml_checked");
  }
  if(action.startsWith("send_contract_")){
    const stage=action.slice("send_contract_".length);
    if(nextContractStage(rows)!==stage)return await result("not_eligible");
    const sample=rows.find(s=>s.stage===stage)!;
    if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
    const filters={company_id:"eq."+company,batch_id:"eq."+sample.batch_id,stage:"eq."+stage,grant_id:"eq."+row.grant_id,connection_attempt_id:"eq."+row.attempt_id,status:"eq.validated"};
    const reserved=await rest(CONTRACT,filters,"PATCH",{status:"submitting",updated_at:now()});
    if(reserved.length!==1)return await result("already_reserved");
    const claimed={...filters,status:"eq.submitting"};
    const review=async(http:number|null)=>{
      await rest(CONTRACT,claimed,"PATCH",{status:"needs_review",http_status:http,updated_at:now()});
      return await result("review_required");
    };
    try{
      if(!await contractGrant(row,user,company))return await review(null);
      const response=await fetch("https://api.wafeq.com/ae/v1/invoices",{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{...providerHeaders(row,key),"Idempotency-Key":sample.idempotency_key,Prefer:"respond-async"},body:sample.payload});
      if(![200,202].includes(response.status)){await response.body?.cancel();return await review(response.status);}
      const v=await response.json();
      const accepted=response.status===202&&["queued","reporting_only"].includes(v.status)||response.status===200&&["delivered","failed"].includes(v.status);
      if(!accepted||typeof v.document_id!=="string"||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(v.document_id))return await review(response.status);
      const saved=await rest(CONTRACT,claimed,"PATCH",{status:"accepted",document_id:v.document_id,submission_status:v.status,http_status:response.status,updated_at:now()});
      if(saved.length!==1)return await result("review_required");
      return await result("accepted");
    }catch{try{return await review(null);}catch{return {operation_status:"review_required"};}}
  }
  if(action==="track_contract"){
    for(const s of rows){
      if(s.status!=="accepted"||!s.document_id)continue;
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      try{
        const response=await fetch("https://api.wafeq.com/ae/v1/invoices/"+encodeURIComponent(s.document_id),{redirect:"error",signal:AbortSignal.timeout(10000),headers:providerHeaders(row,key)});
        if(response.status!==200){await response.body?.cancel();continue;}
        const raw=await response.json();
        const observed=readContractTotal(raw,s);
        const tracking=parseTracking(raw,s,true);
        if(tracking.reason==="identity_mismatch"||observed.reason==="identity_not_verified")continue;
        const changes:Record<string,unknown>={updated_at:now()};
        if(observed.status==="total_matched"||observed.status==="mismatch"){
          changes.observed_total_fils=observed.observed_total_fils;changes.amount_status=observed.status;
        }else if(s.amount_status==="pending"){changes.amount_status="unavailable";}
        if(tracking.reason===null){changes.delivery_status=tracking.delivery_status;changes.provider_document_status=tracking.provider_document_status??null;changes.sandbox_tax_response=tracking.sandbox_tax_response??null;}
        if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
        await rest(CONTRACT,{company_id:"eq."+company,stage:"eq."+s.stage,batch_id:"eq."+s.batch_id,grant_id:"eq."+row.grant_id,document_id:"eq."+s.document_id,status:"eq.accepted",updated_at:"eq."+s.updated_at},"PATCH",changes);
      }catch{/* Retain original acceptance and observations; retry reads only. */}
    }
    return await result("tracking_checked");
  }
  return {operation_status:"review_required"};
}
async function handleCallback(req:Request){
  if(!configured)return page("Sandbox setup is incomplete. Return to ERP.",503);
  const query=new URL(req.url).searchParams;
  const states=query.getAll("state"),codes=query.getAll("code");
  if(states.length!==1||!/^[-_A-Za-z0-9]{43}$/.test(states[0]))return page("This approval link is invalid or expired. Return to InfitBooks and select Refresh connection to check whether you can start again.",400);
  const hash=hex(await digest(states[0]));
  const upgrade=(await rest(TABLE,{select:"*",upgrade_state_hash:"eq."+hash,upgrade_status:"eq.pending",upgrade_expires_at:"gt."+now(),status:"eq.authorized",limit:"1"}))[0] as Row|undefined;
  if(upgrade)return await upgradeCallback(upgrade,hash,query);
  const row=(await rest(TABLE,{select:"*",state_hash:"eq."+hash,status:"eq.pending",expires_at:"gt."+now(),limit:"1"}))[0] as Row|undefined;
  if(!row||!row.pkce_verifier)return page("This approval link is invalid or expired. Return to InfitBooks and select Refresh connection to check whether you can start again.",400);
  const claimed=await rest(TABLE,{attempt_id:"eq."+row.attempt_id,state_hash:"eq."+hash,status:"eq.pending",expires_at:"gt."+now()},"PATCH",{status:"exchanging",state_hash:null,pkce_verifier:null,updated_at:now()});
  if(claimed.length!==1)return page("This request was already used. Return to InfitBooks and select Refresh connection to check its status.",400);
  try{
    if(query.has("error")||codes.length!==1||!codes[0]||codes[0].length>4096||!await activeAccess(row.initiator,row.company_id)){
      await fail(row);return page("Authorization declined or expired. Return to ERP.",400);
    }
    const response=await fetch(TOKEN,{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{"Content-Type":"application/x-www-form-urlencoded",Accept:"application/json"},body:new URLSearchParams({grant_type:"authorization_code",client_id:clientId,client_secret:clientSecret,code:codes[0],redirect_uri:callback,code_verifier:row.pkce_verifier})});
    if(!response.ok){await fail(row);return page("Sandbox authorization failed. Return to ERP and retry.",400);}
    const token=await response.json();
    const expected=row.requested_scopes??["invoices:read"],scopes=grantedScopes(token);
    if(typeof token.access_token!=="string"||!token.access_token.startsWith("wat_test_")||token.external_id!==row.external_id||scopes.length!==expected.length||!expected.every(scope=>scopes.includes(scope))||!/^txpay_[A-Za-z0-9_-]+$/.test(String(token.taxpayer_id??""))||!/^tgr_[A-Za-z0-9_-]+$/.test(String(token.grant_id??""))||!/^1[0-9]{9}$/.test(String(token.tin??""))||!await activeAccess(row.initiator,row.company_id)){
      await fail(row);return page("Sandbox identity could not be verified. Return to ERP.",400);
    }
    // Keep only the approved grant and taxpayer identifiers. Tokens never persist.
    const saved=await finish(row,{status:"authorized",taxpayer_id:token.taxpayer_id,grant_id:token.grant_id,tin:String(token.tin),approved_scopes:scopes});
    if(saved.length!==1)return page("Authorization expired. Return to ERP.",400);
    return page("Sandbox authorization recorded. Return to InfitBooks. If approval still shows as pending, select Refresh connection. No invoices were submitted.");
  }catch{await fail(row);return page("Sandbox authorization failed. Return to ERP and retry.",400);}
}
// Read-only access check: the shared organization API key must be a test key.
async function probe(row:Row|undefined,user:string,company:number){
  if(!row||row.status!=="authorized"||!row.taxpayer_id||!row.grant_id)return {api_status:"authorization_required"};
  const key=Deno.env.get("WAFEQ_SANDBOX_API_KEY")??"";
  if(!/^pk_test_[A-Za-z0-9_-]+$/.test(key))return {api_status:"setup_required"};
  try{
    const response=await fetch("https://api.wafeq.com/ae/v1/invoices?direction=outbound&limit=1&offset=0",{
      method:"GET",redirect:"error",signal:AbortSignal.timeout(15000),
      headers:{Authorization:"Api-Key "+key,"x-ae-taxpayer-id":row.taxpayer_id,"x-ae-grant-id":row.grant_id,Accept:"application/json"},
    });
    // Wafeq documents 403 detail.code=grant_not_active as confirmed revocation.
    // Never return provider bodies, identifiers or messages to the client.
    let revoked=false;
    if(response.status===403){
      try{const error=await response.json();revoked=error?.detail?.code==="grant_not_active";}catch{/* Unverified access. */}
    }else{await response.body?.cancel();}
    if(!await activeAccess(user,company))return {api_status:"access_denied"};
    const current=await getRow(company);
    if(current?.attempt_id!==row.attempt_id||current.grant_id!==row.grant_id||current.status!=="authorized")return {api_status:"authorization_required"};
    if(response.status===200)return {api_status:"verified",checked_at:now()};
    return {api_status:providerAccess(response.status),http_status:response.status,grant_revoked:revoked};
  }catch{return {api_status:"unavailable"};}
}
// No provider calls, no financial writes. Read only the authenticated
// company's exact saved invoice and its local contract history.

const LOCAL_DRAFTS="erp_einvoice_local_drafts";
const ERP_TEST="erp_wafeq_erp_test";
type ErpTest=Sample&{source_id:string;net_fils:number;vat_fils:number;total_fils:number;observed_total_fils:number|null;amount_status:string;xml_status:string;xml_checked_at:string|null;xml_sha256:string|null;xml_result:Record<string,unknown>|null};
async function getErpTest(company:number):Promise<ErpTest|undefined>{
  return (await rest(ERP_TEST,{select:"*",company_id:"eq."+company,limit:"1"}))[0];
}
function publicErpTest(row:Row|undefined,s:ErpTest|undefined){
  if(!s)return null;
  if(!matchesSample(row,s))return {status:"connection_changed"};
  return {...publicSample(row,s),net_fils:s.net_fils,vat_fils:s.vat_fils,total_fils:s.total_fils,observed_total_fils:s.observed_total_fils,amount_status:s.amount_status,xml_status:s.xml_status,xml_checked_at:s.xml_checked_at,xml_sha256:s.xml_sha256,xml_result:s.xml_result};
}
async function latestSandboxEvent(row:Row|undefined,s:ErpTest|undefined){
  if(!matchesSample(row,s)||!s||s.status!=="accepted")return null;
  const events=await rest("erp_wafeq_sandbox_events",{select:"event_type,created_at,status_hint",synthetic_source_id:"eq."+s.source_id,grant_id:"eq."+s.grant_id,is_test:"eq.false",order:"created_at.desc,event_id.desc",limit:"1"});
  return events[0]??null;
}
async function erpTestOperation(row:Row|undefined,user:string,company:number,action:string){
  if(!permitted(row)||!row.tin)return {operation_status:"permission_required"};
  const key=sandboxKey();if(!key)return {operation_status:"setup_required"};
  const result=async(operation_status:string)=>{
    if(!await activeAccess(user,company))return {operation_status:"access_denied"};
    return {operation_status,erp_test:publicErpTest(await getRow(company),await getErpTest(company))};
  };
  if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
  const sample=await getErpTest(company);
  if(action==="prepare_erp_test"){
    if(sample)return await result("already_prepared");
    // Never reads actual invoices, customer profiles or local drafts.
    const test=syntheticErpDraft(row.tin,crypto.randomUUID(),Date.now());
    const payload=JSON.stringify(test.payload);
    try{
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      const response=await fetch("https://api.wafeq.com/ae/v1/invoices/validate",{method:"POST",redirect:"error",signal:AbortSignal.timeout(12000),headers:providerHeaders(row,key),body:payload});
      if(response.status!==200){await response.body?.cancel();return {operation_status:"validation_failed",http_status:response.status};}
      const v=await response.json();
      if(v.invoice_id!==test.payload.invoice_number||v.valid!==true||!Array.isArray(v.errors)||v.errors.length!==0||!Array.isArray(v.warnings)||v.warnings.length!==0||v.invoice_type_code!=="380"||v.route!=="delivery"||v.effective_recipient_id!==test.payload.customer.id)return {operation_status:"validation_failed",http_status:200};
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      await rest(ERP_TEST,{},"POST",{company_id:company,connection_attempt_id:row.attempt_id,taxpayer_id:row.taxpayer_id,grant_id:row.grant_id,source_id:test.payload.source_id,invoice_number:test.payload.invoice_number,idempotency_key:test.payload.invoice_number,payload,net_fils:test.net_fils,vat_fils:test.vat_fils,total_fils:test.total_fils,status:"validated"});
      return await result("prepared");
    }catch{return await result("review_required");}
  }
  if(!sample||!matchesSample(row,sample))return await result("review_required");
  const filters={company_id:"eq."+company,source_id:"eq."+sample.source_id,grant_id:"eq."+row.grant_id,connection_attempt_id:"eq."+row.attempt_id};
  if(action==="recover_erp_test"){
    if(!["submitting","needs_review"].includes(sample.status)||sample.document_id)return await result("not_eligible");
    try{
      const saved=JSON.parse(sample.payload),issue=saved.issue_date;
      if(typeof issue!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(issue))return await result("review_required");
      const expected=syntheticErpDraft(row.tin,sample.source_id,Date.parse(issue+"T00:00:00Z"));
      if(JSON.stringify(expected.payload)!==sample.payload||expected.net_fils!==sample.net_fils||expected.vat_fils!==sample.vat_fils||expected.total_fils!==sample.total_fils||expected.payload.invoice_number!==sample.invoice_number||sample.idempotency_key!==sample.invoice_number)return await result("review_required");
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      // Only a GET with the original immutable key; no retry or new key.
      const response=await fetch("https://api.wafeq.com/ae/v1/submissions/receipt",{method:"GET",redirect:"error",signal:AbortSignal.timeout(10000),headers:{...providerHeaders(row,key),"Idempotency-Key":sample.idempotency_key}});
      if(![200,202].includes(response.status)){await response.body?.cancel();return await result("receipt_unconfirmed");}
      const receipt=readSubmissionReceipt(response.status,await response.json());
      if(!receipt)return await result("receipt_unconfirmed");
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      const detail=await fetch("https://api.wafeq.com/ae/v1/invoices/"+encodeURIComponent(receipt.document_id),{method:"GET",redirect:"error",signal:AbortSignal.timeout(10000),headers:providerHeaders(row,key)});
      if(detail.status!==200){await detail.body?.cancel();return await result("receipt_unconfirmed");}
      const raw=await detail.json();
      if(!matchRecoveredDocument(raw,sample,receipt.document_id))return await result("receipt_unconfirmed");
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      const updated=await rest(ERP_TEST,{...filters,status:"eq."+sample.status,updated_at:"eq."+sample.updated_at,document_id:"is.null"},"PATCH",{status:"accepted",document_id:receipt.document_id,submission_status:receipt.status,http_status:response.status,updated_at:now()});
      return await result(updated.length===1?"receipt_recovered":"receipt_unconfirmed");
    }catch{return await result("receipt_unconfirmed");}
  }
  if(action==="verify_erp_test_xml"){
    if(sample.status!=="accepted"||!sample.document_id)return await result("not_eligible");
    try{
      const saved=JSON.parse(sample.payload),issue=saved.issue_date;
      if(typeof issue!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(issue))return await result("review_required");
      const expected=syntheticErpDraft(row.tin,sample.source_id,Date.parse(issue+"T00:00:00Z"));
      if(JSON.stringify(expected.payload)!==sample.payload||expected.net_fils!==sample.net_fils||expected.vat_fils!==sample.vat_fils||expected.total_fils!==sample.total_fils||expected.payload.invoice_number!==sample.invoice_number)return await result("review_required");
      await verifyContractXml(row,user,company,sample);
      return await result("xml_checked");
    }catch{return await result("tracking_unavailable");}
  }
  if(action==="send_erp_test"){
    if(sample.status!=="validated")return await result("already_reserved");
    const saved=JSON.parse(sample.payload),issue=saved.issue_date;
    if(typeof issue!=="string"||!/^\d{4}-\d{2}-\d{2}$/.test(issue))return await result("review_required");
    const regenerated=syntheticErpDraft(row.tin,sample.source_id,Date.parse(issue+"T00:00:00Z"));
    if(JSON.stringify(regenerated.payload)!==sample.payload||regenerated.total_fils!==sample.total_fils||regenerated.net_fils!==sample.net_fils||regenerated.vat_fils!==sample.vat_fils||sample.idempotency_key!==sample.invoice_number||sample.invoice_number!==regenerated.payload.invoice_number)return await result("review_required");
    if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
    const reserved=await rest(ERP_TEST,{...filters,status:"eq.validated"},"PATCH",{status:"submitting",updated_at:now()});
    if(reserved.length!==1)return await result("already_reserved");
    const claimed={...filters,status:"eq.submitting"};
    const review=async(http:number|null)=>{await rest(ERP_TEST,claimed,"PATCH",{status:"needs_review",http_status:http,updated_at:now()});return await result("review_required");};
    try{
      if(!await contractGrant(row,user,company))return await review(null);
      const response=await fetch("https://api.wafeq.com/ae/v1/invoices",{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{...providerHeaders(row,key),"Idempotency-Key":sample.idempotency_key,Prefer:"respond-async"},body:sample.payload});
      if(![200,202].includes(response.status)){await response.body?.cancel();return await review(response.status);}
      const v=await response.json();
      const accepted=response.status===202&&["queued","reporting_only"].includes(v.status)||response.status===200&&["delivered","failed"].includes(v.status);
      if(!accepted||typeof v.document_id!=="string"||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(v.document_id))return await review(response.status);
      const rows=await rest(ERP_TEST,claimed,"PATCH",{status:"accepted",document_id:v.document_id,submission_status:v.status,http_status:response.status,updated_at:now()});
      return await result(rows.length===1?"accepted":"review_required");
    }catch{try{return await review(null);}catch{return {operation_status:"review_required"};}}
  }
  if(action==="track_erp_test"&&sample.status==="accepted"&&sample.document_id&&/^inv_[A-Za-z0-9_-]{1,100}$/.test(sample.document_id)){
    try{
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      const response=await fetch("https://api.wafeq.com/ae/v1/invoices/"+encodeURIComponent(sample.document_id),{redirect:"error",signal:AbortSignal.timeout(10000),headers:providerHeaders(row,key)});
      if(response.status!==200){await response.body?.cancel();return await result("tracking_unavailable");}
      const raw=await response.json(),observed=readContractTotal(raw,sample),tracking=parseTracking(raw,sample,true);
      if(tracking.reason==="identity_mismatch"||observed.reason==="identity_not_verified")return await result("tracking_unavailable");
      const changes:Record<string,unknown>={updated_at:now()};
      if(observed.status==="total_matched"||observed.status==="mismatch"){changes.observed_total_fils=observed.observed_total_fils;changes.amount_status=observed.status;}
      else if(sample.amount_status==="pending")changes.amount_status="unavailable";
      if(tracking.reason===null){changes.delivery_status=tracking.delivery_status;changes.provider_document_status=tracking.provider_document_status??null;changes.sandbox_tax_response=tracking.sandbox_tax_response??null;}
      if(!await contractGrant(row,user,company))return {operation_status:"permission_required"};
      await rest(ERP_TEST,{...filters,document_id:"eq."+sample.document_id,status:"eq.accepted",updated_at:"eq."+sample.updated_at},"PATCH",changes);
      return await result("tracked");
    }catch{return await result("tracking_unavailable");}
  }
  return await result("not_eligible");
}

const previewUuid=(v:unknown):v is string=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
async function previewErpInvoice(user:string,company:number,invoiceId:unknown,options:unknown=null,recheckHash:string|null=null){
  if(!previewUuid(invoiceId))return {status:"blocked",reason:"invalid_document_id",send_enabled:false};
  const fields="id,company_id,project_id,quote_id,family_id,status,kind,billing_mode,invoice_number,subject,issued_at,supply_date,installment_percent,taxable_base_fils,prior_net_fils,net_fils,vat_fils,total_fils,lines,company_snapshot,customer_snapshot,version";
  const selected=await rest("erp_invoices",{select:fields,company_id:"eq."+company,id:"eq."+invoiceId,status:"eq.issued",limit:"1"});
  if(selected.length!==1)return {status:"blocked",reason:"invoice_unavailable",send_enabled:false};
  const row=selected[0];
  let history=[row],historyComplete=false;
  if(previewUuid(row.quote_id)&&previewUuid(row.family_id)){
    history=await rest("erp_invoices",{select:fields,company_id:"eq."+company,family_id:"eq."+row.family_id,status:"eq.issued",order:"issued_at.asc,id.asc",limit:"101"});
    historyComplete=history.length<=100&&history.some(x=>x.id===row.id&&x.version===row.version);
    if(!historyComplete)history=[row];
  }
  let manualCandidates=[],manualCandidatesComplete=false;
  if(!row.quote_id&&previewUuid(row.project_id)){
    manualCandidates=await rest("erp_invoices",{select:fields,company_id:"eq."+company,project_id:"eq."+row.project_id,status:"eq.issued",order:"issued_at.asc,id.asc",limit:"101"});
    manualCandidatesComplete=manualCandidates.length<=100;
    if(!manualCandidatesComplete)manualCandidates=[];
  }
  const ids=[...new Set([row.id,...history.map(x=>x.id),...manualCandidates.map(x=>x.id)])];
  if(!ids.every(previewUuid))return {status:"blocked",reason:"invalid_history",send_enabled:false};
  const filter="in.("+ids.join(",")+")";
  const [credits,removals,sellerProfiles]=await Promise.all([
    rest("erp_invoice_credits",{select:"invoice_id,project_id,net_fils,vat_fils,total_fils,created_at,credit_date",company_id:"eq."+company,invoice_id:filter,limit:"101"}),
    rest("erp_record_removals",{select:"record_id",company_id:"eq."+company,entity:"eq.erp_invoices",record_id:filter,limit:"101"}),
    rest("erp_einvoice_company_profiles",{select:"tin,street,city,emirate",company_id:"eq."+company,limit:"1"})
  ]);
  const mark=(x:Record<string,unknown>)=>{
    const matching=credits.filter(c=>c.invoice_id===x.id);
    const credit=matching.length===1?matching[0]:null;
    return {...x,_einvoice_credited:matching.length>0,_einvoice_removed:removals.some(c=>c.record_id===x.id),
      _einvoice_full_credit:!!credit&&credit.project_id===x.project_id&&credit.net_fils===x.net_fils&&credit.vat_fils===x.vat_fils&&credit.total_fils===x.total_fils,
      _einvoice_credit_created_at:credit?.created_at??null,_einvoice_credit_date:credit?.credit_date??null};
  };
  const buyerId=row.customer_snapshot?.id;
  let currentBuyer=null,buyerProfile=null;
  if(previewUuid(buyerId)){
    const [buyers,profiles]=await Promise.all([
      rest("erp_customers",{select:"id,name,trn,address,customer_type",company_id:"eq."+company,id:"eq."+buyerId,limit:"1"}),
      rest("erp_einvoice_customer_profiles",{select:"tin,street,city,emirate,licence_number,licence_authority",company_id:"eq."+company,customer_id:"eq."+buyerId,limit:"1"})
    ]);
    currentBuyer=buyers[0]??null;buyerProfile=profiles[0]??null;
  }
  if(!await activeAccess(user,company))return {status:"blocked",reason:"access_denied",send_enabled:false};
  const prepared=guideErpInvoice(mark(row),{history:history.map(mark),historyComplete,sellerProfile:sellerProfiles[0]??null,buyerProfile,currentBuyer,manualCandidates:manualCandidates.map(mark),manualCandidatesComplete},options);
  if(options===null||prepared.draft_status!=="draft_prepared")return prepared;
  // Point-in-time local evidence only; not a transactional approval or send queue.
  const evidence={draft_status:"draft_prepared",send_enabled:false,draft:prepared.draft,confirmed_stage:prepared.confirmed_stage,supply_date:prepared.supply_date,base_fils:prepared.base_fils,net_fils:prepared.net_fils,vat_fils:prepared.vat_fils,total_fils:prepared.total_fils,prior_net_fils:prepared.draft_prior_net_fils,remaining_fils:prepared.draft_remaining_fils,history_mode:prepared.history_mode,prior_credit_count:prepared.reversed_history_count,draft_requirements:prepared.draft_requirements,seller_snapshot:{name:row.company_snapshot?.legal_name,trn:row.company_snapshot?.trn,address:row.company_snapshot?.address},seller_profile:sellerProfiles[0]??null,buyer_snapshot:{id:row.customer_snapshot?.id,name:row.customer_snapshot?.name,trn:row.customer_snapshot?.trn,address:row.customer_snapshot?.address}};
  const fingerprint=hex(await digest(JSON.stringify({source_version:row.version,evidence})));
  if(recheckHash!==null){
    if(!await activeAccess(user,company))return {status:"blocked",reason:"access_denied",send_enabled:false};
    return {status:fingerprint===recheckHash?"local_evidence_matches":"local_evidence_changed",send_enabled:false};
  }
  const filters={select:"id,prepared_at,source_version",company_id:"eq."+company,invoice_id:"eq."+invoiceId,content_sha256:"eq."+fingerprint,limit:"1"};
  if(!await activeAccess(user,company))return {status:"blocked",reason:"access_denied",send_enabled:false};
  let saved=(await rest(LOCAL_DRAFTS,filters))[0];
  if(!saved){
    try{await rest(LOCAL_DRAFTS,{},"POST",{company_id:company,invoice_id:invoiceId,source_version:row.version,content_sha256:fingerprint,evidence,prepared_by:user});}catch{/* Concurrent identical request may already have committed. */}
    saved=(await rest(LOCAL_DRAFTS,filters))[0];
  }
  if(!saved||!await activeAccess(user,company))return {...prepared,draft:null,draft_status:"blocked",draft_reason:"draft_save_unconfirmed",send_enabled:false};
  return {...prepared,archive_id:saved.id,archive_prepared_at:saved.prepared_at,archive_sha256:fingerprint,archive_status:"saved_locally"};
}

// Read-only preflight; external review requirements stay open.
async function recheckLocalDraft(user:string,company:number,draftId:unknown){
  const blocked=(reason:string)=>({status:"blocked",reason,send_enabled:false});
  if(!previewUuid(draftId))return blocked("invalid_draft_id");
  const rows=await rest(LOCAL_DRAFTS,{select:"id,invoice_id,source_version,content_sha256,evidence",company_id:"eq."+company,id:"eq."+draftId,limit:"1"});
  if(rows.length!==1)return blocked("draft_unavailable");
  const saved=rows[0],e=saved.evidence;
  if(!e||e.send_enabled!==false||e.draft_status!=="draft_prepared"||!previewUuid(saved.invoice_id)||typeof saved.content_sha256!=="string"||!/^[a-f0-9]{64}$/.test(saved.content_sha256))return blocked("invalid_archive");
  const guide=await previewErpInvoice(user,company,saved.invoice_id);
  if(guide.status!=="prepared_locally")return blocked("source_unavailable_or_ineligible");
  if(guide.history_mode!==e.history_mode)return blocked("history_mode_changed");
  const priorIds:string[]=[];
  const refs=e.draft?.preceding_invoices??[];
  if(!Array.isArray(refs)||refs.length>20)return blocked("invalid_archive_references");
  if(e.history_mode==="manual"){
    for(const ref of refs){
      if(!ref||typeof ref.invoice_number!=="string"||typeof ref.issue_date!=="string")return blocked("invalid_archive_references");
      const candidates=(guide.prior_candidates??[]).filter((p:any)=>p.invoice_number===ref.invoice_number&&p.issue_date===ref.issue_date);
      if(candidates.length!==1||!previewUuid(candidates[0].id))return blocked("prior_reference_changed");
      priorIds.push(candidates[0].id);
    }
  }else if(e.history_mode!=="linked")return blocked("invalid_archive");
  const result=await previewErpInvoice(user,company,saved.invoice_id,{due_date:e.draft?.due_date,stage:e.confirmed_stage,prior_ids:priorIds,scope_confirmed:true,history_confirmed:true,details_confirmed:true},saved.content_sha256);
  if(!await activeAccess(user,company))return blocked("access_denied");
  if(result.status==="local_evidence_matches")return {status:"local_evidence_matches",requirements:e.draft_requirements??[],send_enabled:false};
  if(result.status==="local_evidence_changed")return blocked("local_evidence_changed");
  return blocked("current_preparation_blocked");
}

// A single explicit user confirmation produces a historical local receipt.
// Neither this receipt nor an evidence match can authorize production sending.
async function prepareReviewedDraft(user:string,company:number,invoiceId:unknown,options:unknown){
  const prepared=await previewErpInvoice(user,company,invoiceId,options);
  if(prepared.draft_status!=="draft_prepared"||prepared.archive_status!=="saved_locally"||!previewUuid(prepared.archive_id))return prepared;
  const blocked={...prepared,local_recheck:{status:"unavailable",send_enabled:false},local_review:{status:"review_unconfirmed",send_enabled:false}};
  try{
    const check=await recheckLocalDraft(user,company,prepared.archive_id);
    if(check.status!=="local_evidence_matches")return {...blocked,local_recheck:check};
    if(!await activeAccess(user,company))return {status:"blocked",reason:"access_denied",send_enabled:false};
    const response=await fetch(base+"/rest/v1/rpc/erp_record_einvoice_local_review",{method:"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_company:company,p_draft:prepared.archive_id,p_user:user,p_fingerprint:prepared.archive_sha256})});
    if(!response.ok){await response.body?.cancel();return {...blocked,local_recheck:check};}
    const receipt=await response.json();
    if(receipt?.status!=="local_review_recorded"||receipt.draft_id!==prepared.archive_id||receipt.send_enabled!==false)return {...blocked,local_recheck:check};
    if(!await activeAccess(user,company))return {status:"blocked",reason:"access_denied",send_enabled:false};
    return {...prepared,local_recheck:check,local_review:receipt};
  }catch{return blocked;}
}

// Historical local evidence only. No provider call, approval, or mutation.
async function listLocalDrafts(user:string,company:number){
  const rows=await rest(LOCAL_DRAFTS,{select:"id,company_id,invoice_id,source_version,prepared_at,content_sha256,evidence",company_id:"eq."+company,order:"prepared_at.desc,id.desc",limit:"51"});
  if(rows.some(r=>r.company_id!==company||!previewUuid(r.invoice_id)))throw Error("invalid draft scope");
  const page=rows.slice(0,50),ids=[...new Set(page.map(r=>r.invoice_id))];
  const filter="in.("+ids.join(",")+")";
  const [sources,credits,removals]=ids.length?await Promise.all([
    rest("erp_invoices",{select:"id,version,status,kind",company_id:"eq."+company,id:filter,limit:"51"}),
    rest("erp_invoice_credits",{select:"invoice_id",company_id:"eq."+company,invoice_id:filter,limit:"51"}),
    rest("erp_record_removals",{select:"record_id",company_id:"eq."+company,entity:"eq.erp_invoices",record_id:filter,limit:"51"})
  ]):[[],[],[]];
  const reviewIds=page.map(r=>r.id);
  if(!reviewIds.every(previewUuid))throw Error("invalid review scope");
  const receipts=reviewIds.length?await rest("erp_einvoice_local_reviews",{select:"draft_id,evidence_sha256,reviewed_at,send_enabled",draft_id:"in.("+reviewIds.join(",")+")",limit:"51"}):[];
  if(!await activeAccess(user,company))return json({error:"Company access denied"},403);
  const draft_rows=page.map(r=>{
    const e=r.evidence??{},source=sources.find(s=>s.id===r.invoice_id);
    const state=!source?"source_unavailable":removals.some(s=>s.record_id===r.invoice_id)?"removed":credits.some(s=>s.invoice_id===r.invoice_id)?"credited":source.status!=="issued"||source.kind!=="tax_invoice"?"not_eligible":source.version!==r.source_version?"source_changed":"version_matches";
    const receipt=receipts.find(x=>x.draft_id===r.id&&x.evidence_sha256===r.content_sha256&&x.send_enabled===false);
    return {id:r.id,company_id:r.company_id,invoice_id:r.invoice_id,source_version:r.source_version,prepared_at:r.prepared_at,content_sha256:r.content_sha256,invoice_number:e.draft?.invoice_number??null,buyer_name:e.buyer_snapshot?.name??null,net_fils:e.net_fils??null,vat_fils:e.vat_fils??null,total_fils:e.total_fils??null,stage:e.confirmed_stage??null,requirements:Array.isArray(e.draft_requirements)?e.draft_requirements:[],source_state:state,local_review_at:receipt?.reviewed_at??null,send_enabled:false};
  });
  return json({draft_rows,truncated:rows.length>50,send_enabled:false});
}

// Actual provider Sandbox copies are independent of local, live and fixture registers.
async function loadCustomerSandboxSource(company:number,invoiceId:string){
  if(!previewUuid(invoiceId))return null;
  const fields="id,company_id,version,status,kind,billing_mode,invoice_number,subject,issued_at,installment_percent,taxable_base_fils,net_fils,vat_fils,total_fils,lines";
  const rows=await rest("erp_invoices",{select:fields,company_id:"eq."+company,id:"eq."+invoiceId,status:"eq.issued",limit:"1"});
  if(rows.length!==1)return null;
  const [credits,removals]=await Promise.all([
    rest("erp_invoice_credits",{select:"invoice_id",company_id:"eq."+company,invoice_id:"eq."+invoiceId,limit:"1"}),
    rest("erp_record_removals",{select:"record_id",company_id:"eq."+company,record_id:"eq."+invoiceId,entity:"eq.erp_invoices",limit:"1"})
  ]);
  return {...rows[0],_einvoice_credited:credits.length>0,_einvoice_removed:removals.length>0};
}
const customerSandboxActions=["sandbox_invoice_list","sandbox_invoice_prepare","sandbox_invoice_validate","sandbox_invoice_submit","sandbox_invoice_track","sandbox_invoice_recover","sandbox_invoice_verify_xml","sandbox_credit_prepare","sandbox_practice_prepare"];
// Independently verify the actual provider UBL; do not infer tax correctness
// from a submission receipt or even a matching total. The existing database
// verifier checks the one-line standard-rated invoice shape and both parties.
async function verifyCustomerSandboxXml(row:Row,key:string,saved:any){
  if(!row.tin||saved.scenario!=="delivery"||saved.company_id!==row.company_id||saved.grant_id!==row.grant_id||saved.connection_attempt_id!==row.attempt_id||saved.taxpayer_id!==row.taxpayer_id)return null;
  const payload=JSON.parse(saved.payload),buyer=payload.customer?.id;
  if(!/^0235:1[0-9]{9}$/.test(buyer??"")||payload.invoice_number!==saved.invoice_number||payload.source_id!==saved.id||payload.customer.vat_number!==buyer.slice(5)+"00003")return null;
  const downloaded=await downloadContractXml(row,key,saved.document_id);
  if(!downloaded.ok){console.warn("WAFEQ_SANDBOX_XML_UNAVAILABLE",JSON.stringify({reason:downloaded.reason,...(downloaded.redirect_host?{redirect_host:downloaded.redirect_host}:{})}));return null;}
  const expected={invoice_number:saved.invoice_number,issue_date:payload.issue_date,seller_tin:row.tin,seller_trn:row.tin+"00003",buyer_tin:buyer.slice(5),buyer_trn:payload.customer.vat_number,net_fils:saved.net_fils,vat_fils:saved.vat_fils,total_fils:saved.total_fils,preceding_invoices:[]};
  const response=await fetch(base+"/rest/v1/rpc/erp_verify_wafeq_contract_xml",{method:"POST",redirect:"error",signal:AbortSignal.timeout(12000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json"},body:JSON.stringify({p_xml:downloaded.xml,p_expected:expected})});
  if(!response.ok){await response.body?.cancel();return null;}
  return {sha256:downloaded.sha256,evidence:await response.json()};
}

Deno.serve(async(req:Request)=>{
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
  try{
    if(req.method==="GET")return await handleCallback(req);
    if(req.method!=="POST")return json({error:"Method not allowed"},405);
    // Public gateway is necessary for OAuth callback; every POST independently verifies the actual user session.
    const user=await caller(req);
    if(!user)return json({error:"Authentication required"},401);
    const raw=await req.text();
    if(raw.length>4096)return json({error:"Invalid request"},400);
    const data=JSON.parse(raw);
    if(raw.length>1024&&!["prepare_erp_draft","prepare_reviewed_erp_draft"].includes(data.action))return json({error:"Invalid request"},400);
    const company=data.company_id;
    if(!Number.isInteger(company)||company<=0||![...customerSandboxActions,"status","start","start_customer","probe","upgrade","validate_sample","send_sample","track_sample","validate_percentage_fixtures","prepare_contract","send_contract_advance","send_contract_progress","send_contract_final","track_contract","verify_contract_xml","preview_erp_invoice","prepare_erp_draft","prepare_erp_test","send_erp_test","track_erp_test","verify_erp_test_xml","recover_erp_test","list_local_drafts","recheck_local_draft","prepare_reviewed_erp_draft","production_gate"].includes(data.action))return json({error:"Invalid request"},400);
    if(!await requestAccess(req,company)||!await activeAccess(user,company))return json({error:"Company access denied"},403);
    if(customerSandboxActions.includes(data.action)){
      let verifiedGrant:string|null=null;
      const workflow=createCustomerSandboxWorkflow({
        rest,loadSource:loadCustomerSandboxSource,
        allowed:async(id:string,companyId:number)=>id===user&&companyId===company&&await requestAccess(req,companyId)&&await activeAccess(id,companyId),
        getConnection:async(companyId:number)=>{
          const row=await getRow(companyId);
          if(!row||!permitted(row))return null;
          const binding=row.attempt_id+":"+row.grant_id;
          if(verifiedGrant===binding)return row;
          if((await probe(row,user,companyId)).api_status!=="verified")return null;
          verifiedGrant=binding;
          return row;
        },
        provider:createWafeqSandboxProvider({getKey:sandboxKey,parseTracking,verifyXml:verifyCustomerSandboxXml})
      });
      return json(await workflow(user,company,data.action,data));
    }
    if(data.action==="list_local_drafts")return await listLocalDrafts(user,company);
    if(data.action==="recheck_local_draft")return json(await recheckLocalDraft(user,company,data.draft_id));
    if(data.action==="preview_erp_invoice")return json(await previewErpInvoice(user,company,data.invoice_id));
    if(data.action==="prepare_erp_draft")return json(await previewErpInvoice(user,company,data.invoice_id,data.options??{}));
    if(data.action==="prepare_reviewed_erp_draft")return json(await prepareReviewedDraft(user,company,data.invoice_id,data.options??{}));
    if(data.action==="production_gate")return json({mode:"sandbox_only",send_enabled:false,requirements:["live_asp_subscription","live_company_onboarding","verified_seller_and_buyer_identity","tax_and_credit_note_review","live_submission_and_tracking_acceptance"]});
    const existing=await getRow(company);
    if(data.action==="status"){
      const access=existing?.status==="authorized"&&!["pending","exchanging"].includes(upgradeState(existing))?await probe(existing,user,company):{api_status:"authorization_required"};
      const reconnect=reconnectAllowed(access);
      return json({environment:"sandbox",configured,...access,provider_setup:{callback_ready:callbackConfig!==null,callback_kind:callbackConfig?.kind??"unavailable",hosted_callback_ready:callbackConfig?.kind==="hosted",oauth_credentials_ready:/^ocl_[A-Za-z0-9_-]+$/.test(clientId)&&!!clientSecret,api_key_ready:sandboxKey()!==null},state:reconnect?"retry":stateOf(existing),...pendingWindow(existing,user),...(existing?.status==="authorized"?{tin:existing.tin,invoice_permission:existing.approved_scopes.includes("invoices:write"),upgrade_state:upgradeState(existing),sample:publicSample(existing,await getSample(company)),contract:contractPublic(existing,await contractRows(company)),erp_test:publicErpTest(existing,await getErpTest(company)),erp_test_webhook:await latestSandboxEvent(existing,await getErpTest(company))}: {})});
    }
    if(["prepare_erp_test","send_erp_test","track_erp_test","verify_erp_test_xml","recover_erp_test"].includes(data.action))return json(await erpTestOperation(existing,user,company,data.action));
    if(data.action==="upgrade")return await startUpgrade(existing,user);
    if(data.action==="validate_sample")return json(await validateSample(existing,user,company));
    if(data.action==="validate_percentage_fixtures")return json(await validatePercentageFixtures(existing,user,company));
    if(["prepare_contract","send_contract_advance","send_contract_progress","send_contract_final","track_contract","verify_contract_xml"].includes(data.action))return json(await contractOperation(existing,user,company,data.action));
    if(data.action==="send_sample")return json(await sendSample(existing,user,company));
    if(data.action==="track_sample")return json(await trackSample(existing,user,company));
    if(data.action==="probe")return json(await probe(existing,user,company));
    if(!configured||(data.action==="start_customer"&&!sandboxKey()))return json({error:"Administrator must configure sandbox credentials first"},409);
    if(existing&&["pending","exchanging","authorized"].includes(stateOf(existing))){
      // Reconnect only after a current grant-specific refusal, never on timeout or invalid shared key.
      if(existing.status!=="authorized"||["pending","exchanging"].includes(upgradeState(existing)))return json({error:"Existing authorization or attempt. Refresh status."},409);
      const access=await probe(existing,user,company);
      if(!reconnectAllowed(access))return json({error:"Existing authorization or connection check unavailable. Refresh status."},409);
    }
    const state=b64(bytes(32)),verifier=b64(bytes(64)),attempt=crypto.randomUUID(),external="almaskan-sandbox-"+attempt;
    const requestedScopes=data.action==="start_customer"?["invoices:read","invoices:write"]:["invoices:read"];
    const record={...clearUpgrade,company_id:company,attempt_id:attempt,initiator:user,requested_scopes:requestedScopes,approved_scopes:["invoices:read"],state_hash:hex(await digest(state)),pkce_verifier:verifier,external_id:external,status:"pending",expires_at:new Date(Date.now()+600000).toISOString(),taxpayer_id:null,grant_id:null,tin:null,updated_at:now()};
    if(existing){
      const changed=await rest(TABLE,{attempt_id:"eq."+existing.attempt_id,status:"eq."+existing.status,grant_id:existing.grant_id?"eq."+existing.grant_id:"is.null"},"PATCH",record);
      if(changed.length!==1)return json({error:"Another authorization attempt started"},409);
    }else{
      await rest(TABLE,{},"POST",record);
    }
    const url=new URL(AUTH);
    url.search=new URLSearchParams({response_type:"code",client_id:clientId,redirect_uri:callback,scope:data.action==="start_customer"?WRITE_SCOPE:SCOPE,state,code_challenge:b64(await digest(verifier)),code_challenge_method:"S256",grant_label:"InfitBooks Sandbox",external_id:external}).toString();
    return json({authorization_url:url.toString(),...approvalWindow(record.expires_at,true)});
  }catch(error){
    const info=diagnostic(error);
    reportEdgeIncident("wafeq-sandbox-connect","request",sandboxFailureReason(info));
    console.error("WAFEQ_SANDBOX_FAILURE",JSON.stringify(info));
    return req.method==="GET"?page("Sandbox authorization unavailable. Return to ERP.",503):json({error:"Sandbox authorization unavailable. Try again later.",code:info.public_code},503);
  }
});
