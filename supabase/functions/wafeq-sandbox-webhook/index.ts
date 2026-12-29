import {createConfiguredEdgeReporter} from "../_shared/edge_incident.mjs";
const reportEdgeIncident=createConfiguredEdgeReporter();
import {verifyWebhook,parseSandboxEvent} from "./webhook_security.mjs";
const base=Deno.env.get("SUPABASE_URL")??"",service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
const secrets=[Deno.env.get("WAFEQ_SANDBOX_WEBHOOK_SECRET"),Deno.env.get("WAFEQ_SANDBOX_WEBHOOK_PREVIOUS_SECRET")].filter(Boolean);
const table="erp_wafeq_sandbox_events";
const respond=(status:number)=>new Response(null,{status,headers:{"Cache-Control":"no-store"}});
async function db(table:string,filters:Record<string,string>,body?:unknown){
  const r=await fetch(base+"/rest/v1/"+table+"?"+new URLSearchParams(filters),{method:body===undefined?"GET":"POST",redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json",Prefer:body===undefined?"return=representation":"resolution=ignore-duplicates,return=representation"},...(body===undefined?{}:{body:JSON.stringify(body)})});
  if(!r.ok){await r.body?.cancel();throw Error("storage unavailable");}
  const v=await r.json();if(!Array.isArray(v))throw Error("invalid storage response");return v;
}
async function boundedBody(req:Request){
  if(!req.body)return null;
  const limit=131072;
  if(Number(req.headers.get("content-length")??0)>limit){await req.body.cancel();return null;}
  const reader=req.body.getReader(),chunks:Uint8Array[]=[];
  let size=0;
  try{while(true){const r=await reader.read();if(r.done)break;size+=r.value.length;if(size>limit){await reader.cancel();return null;}chunks.push(r.value);}}
  finally{reader.releaseLock();}
  const raw=new Uint8Array(size);let p=0;for(const c of chunks){raw.set(c,p);p+=c.length;}return raw;
}
Deno.serve(async req=>{
  if(req.method!=="POST")return respond(405);
  // Fail closed before parsing untrusted input; sandbox secret is never a live secret.
  if(!secrets.length||!base.startsWith("https://")||!service)return respond(503);
  let verified=false;
  try{
    const raw=await boundedBody(req);if(!raw)return respond(413);
    if(!await verifyWebhook(raw,req.headers,secrets))return respond(401);
    verified=true;
    let payload:unknown;
    try{payload=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(raw));}catch{return respond(400);}
    const event=parseSandboxEvent(payload,req.headers.get("webhook-id"));
    if(!event)return respond(400);
    if(event.ignored)return respond(204);
    const digest=Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",raw)),x=>x.toString(16).padStart(2,"0")).join("");
    const saved=await db(table,{select:"body_sha256",event_id:"eq."+event.fields.event_id,limit:"1"});
    if(saved.length)return respond(saved[0].body_sha256===digest?204:409);
    let sourceId:string|null=null,grantId:string|null=null;
    if(!event.fields.is_test){
      const filters={select:"company_id,source_id,document_id,taxpayer_id,grant_id,connection_attempt_id,invoice_number",status:"eq.accepted",taxpayer_id:"eq."+event.taxpayer_id,limit:"2",...(event.document_id?{document_id:"eq."+event.document_id}:{}),...(event.source_id?{source_id:"eq."+event.source_id}:{})};
      const samples=await db("erp_wafeq_erp_test",filters);
      if(samples.length!==1)return respond(204);
      const s=samples[0];
      if(!event.grant_ids.includes(s.grant_id)||(event.invoice_number!==null&&event.invoice_number!==s.invoice_number))return respond(204);
      const connection=await db("erp_wafeq_sandbox_connections",{select:"tin,approved_scopes",company_id:"eq."+s.company_id,attempt_id:"eq."+s.connection_attempt_id,taxpayer_id:"eq."+s.taxpayer_id,grant_id:"eq."+s.grant_id,status:"eq.authorized",limit:"1"});
      if(connection.length!==1||"0235:"+connection[0].tin!==event.participant_id||!connection[0].approved_scopes?.includes("invoices:write"))return respond(204);
      sourceId=s.source_id;grantId=s.grant_id;
    }
    // Store minimal immutable evidence. No event updates invoice or tax status.
    await db(table,{on_conflict:"event_id"},{...event.fields,body_sha256:digest,synthetic_source_id:sourceId,grant_id:grantId});
    const durable=await db(table,{select:"body_sha256",event_id:"eq."+event.fields.event_id,limit:"1"});
    if(durable.length!==1){reportEdgeIncident("wafeq-sandbox-webhook","webhook","completion_unconfirmed");return respond(503);}
    return respond(durable[0].body_sha256===digest?204:409);
  }catch{if(verified)reportEdgeIncident("wafeq-sandbox-webhook","webhook","storage_unavailable");return respond(503);}
});
