// Sandbox-only OAuth authorization. No financial API or token persistence.
const AUTH="https://einvoicing.wafeq.com/sandbox/oauth/authorize";
const TOKEN="https://einvoicing.wafeq.com/sandbox/oauth/token";
const SCOPE="invoices:read";
const TABLE="erp_wafeq_sandbox_connections";
const base=Deno.env.get("SUPABASE_URL")??"";
const service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")??"";
const clientId=Deno.env.get("WAFEQ_SANDBOX_CLIENT_ID")??"";
const clientSecret=Deno.env.get("WAFEQ_SANDBOX_CLIENT_SECRET")??"";
const callback=base+"/functions/v1/wafeq-sandbox-connect";
const configured=/^ocl_[A-Za-z0-9_-]+$/.test(clientId)&&clientSecret.length>0&&base.startsWith("https://")&&service.length>0;
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization,apikey,content-type,x-client-info","Access-Control-Allow-Methods":"POST,OPTIONS","Cache-Control":"no-store","Referrer-Policy":"no-referrer"};
const json=(body:unknown,status=200)=>Response.json(body,{status,headers:cors});
const page=(message:string,status=200)=>new Response(message,{status,headers:{"Content-Type":"text/plain; charset=utf-8","Cache-Control":"no-store","Referrer-Policy":"no-referrer","X-Content-Type-Options":"nosniff"}});
const bytes=(n:number)=>crypto.getRandomValues(new Uint8Array(n));
const b64=(data:Uint8Array)=>btoa(String.fromCharCode(...data)).replaceAll("+","-").replaceAll("/","_").replace(/=+$/,"");
const digest=async(s:string)=>new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(s)));
const hex=(data:Uint8Array)=>Array.from(data,x=>x.toString(16).padStart(2,"0")).join("");
const now=()=>new Date().toISOString();
type Row={company_id:number;attempt_id:string;initiator:string;state_hash:string|null;pkce_verifier:string|null;external_id:string;status:string;expires_at:string;taxpayer_id:string|null;grant_id:string|null;tin:string|null};
function params(filters:Record<string,string>){return new URLSearchParams(filters).toString();}
async function rest(table:string,filters:Record<string,string>,method="GET",body?:unknown){
  const response=await fetch(base+"/rest/v1/"+table+"?"+params(filters),{method,redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:"Bearer "+service,"Content-Type":"application/json",Prefer:"return=representation"},...(body===undefined?{}:{body:JSON.stringify(body)})});
  if(!response.ok)throw new Error("database request failed");
  const data=await response.json();
  if(!Array.isArray(data))throw new Error("invalid database response");
  return data;
}
async function activeAccess(user:string,company:number){
  const members=await rest("erp_members",{select:"user_id",user_id:"eq."+user,active:"eq.true",role:"eq.admin",limit:"1"});
  if(members.length!==1)return false;
  const access=await rest("erp_company_access",{select:"company_id",user_id:"eq."+user,company_id:"eq."+company,limit:"1"});
  return access.length===1;
}
async function caller(req:Request){
  const auth=req.headers.get("Authorization")??"";
  if(!/^Bearer [^ ]+$/.test(auth))return null;
  const response=await fetch(base+"/auth/v1/user",{redirect:"error",signal:AbortSignal.timeout(10000),headers:{apikey:service,Authorization:auth}});
  if(!response.ok)return null;
  const user=await response.json();
  return typeof user.id==="string"&&/^[0-9a-f-]{36}$/.test(user.id)?user.id:null;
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
async function handleCallback(req:Request){
  if(!configured)return page("Sandbox setup is incomplete. Return to ERP.",503);
  const query=new URL(req.url).searchParams;
  const states=query.getAll("state"),codes=query.getAll("code");
  if(states.length!==1||!/^[-_A-Za-z0-9]{43}$/.test(states[0]))return page("Invalid or expired authorization.",400);
  const hash=hex(await digest(states[0]));
  const row=(await rest(TABLE,{select:"*",state_hash:"eq."+hash,status:"eq.pending",expires_at:"gt."+now(),limit:"1"}))[0] as Row|undefined;
  if(!row||!row.pkce_verifier)return page("Invalid or expired authorization.",400);
  const claimed=await rest(TABLE,{attempt_id:"eq."+row.attempt_id,state_hash:"eq."+hash,status:"eq.pending",expires_at:"gt."+now()},"PATCH",{status:"exchanging",state_hash:null,pkce_verifier:null,updated_at:now()});
  if(claimed.length!==1)return page("Authorization already used.",400);
  try{
    if(query.has("error")||codes.length!==1||!codes[0]||codes[0].length>4096||!await activeAccess(row.initiator,row.company_id)){
      await fail(row);return page("Authorization declined or expired. Return to ERP.",400);
    }
    const response=await fetch(TOKEN,{method:"POST",redirect:"error",signal:AbortSignal.timeout(20000),headers:{"Content-Type":"application/x-www-form-urlencoded",Accept:"application/json"},body:new URLSearchParams({grant_type:"authorization_code",client_id:clientId,client_secret:clientSecret,code:codes[0],redirect_uri:callback,code_verifier:row.pkce_verifier})});
    if(!response.ok){await fail(row);return page("Sandbox authorization failed. Return to ERP and retry.",400);}
    const token=await response.json();
    if(typeof token.access_token!=="string"||!token.access_token.startsWith("wat_test_")||token.external_id!==row.external_id||!/^txpay_[A-Za-z0-9_-]+$/.test(String(token.taxpayer_id??""))||!/^tgr_[A-Za-z0-9_-]+$/.test(String(token.grant_id??""))||!/^1[0-9]{9}$/.test(String(token.tin??""))||!await activeAccess(row.initiator,row.company_id)){
      await fail(row);return page("Sandbox identity could not be verified. Return to ERP.",400);
    }
    // Keep only the approved grant and taxpayer identifiers. Tokens never persist.
    const saved=await finish(row,{status:"authorized",taxpayer_id:token.taxpayer_id,grant_id:token.grant_id,tin:String(token.tin)});
    if(saved.length!==1)return page("Authorization expired. Return to ERP.",400);
    return page("Sandbox authorization recorded. Return to Al Maskan ERP and click Refresh connection. No invoices were submitted.");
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
    // Never forward provider response bodies or invoice data. Success is limited to this read endpoint.
    await response.body?.cancel();
    if(!await activeAccess(user,company))return {api_status:"access_denied"};
    const current=await getRow(company);
    if(current?.attempt_id!==row.attempt_id||current.status!=="authorized")return {api_status:"authorization_required"};
    if(response.status===200)return {api_status:"verified",checked_at:now()};
    if([401,403,404].includes(response.status))return {api_status:"rejected",http_status:response.status};
    return {api_status:"unavailable",http_status:response.status};
  }catch{return {api_status:"unavailable"};}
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
    if(raw.length>1024)return json({error:"Invalid request"},400);
    const data=JSON.parse(raw);
    const company=data.company_id;
    if(!Number.isInteger(company)||company<=0||!["status","start","probe"].includes(data.action))return json({error:"Invalid request"},400);
    if(!await activeAccess(user,company))return json({error:"Company access denied"},403);
    const existing=await getRow(company);
    if(data.action==="status")return json({configured,state:stateOf(existing),...(existing?.status==="authorized"?{tin:existing.tin}: {})});
    if(data.action==="probe")return json(await probe(existing,user,company));
    if(!configured)return json({error:"Administrator must configure sandbox credentials first"},409);
    if(existing&&["pending","exchanging","authorized"].includes(stateOf(existing)))return json({error:"Existing authorization or attempt. Refresh status."},409);
    const state=b64(bytes(32)),verifier=b64(bytes(64)),attempt=crypto.randomUUID(),external="almaskan-sandbox-"+attempt;
    const record={company_id:company,attempt_id:attempt,initiator:user,state_hash:hex(await digest(state)),pkce_verifier:verifier,external_id:external,status:"pending",expires_at:new Date(Date.now()+600000).toISOString(),taxpayer_id:null,grant_id:null,tin:null,updated_at:now()};
    if(existing){
      const changed=await rest(TABLE,{attempt_id:"eq."+existing.attempt_id,status:"eq."+existing.status},"PATCH",record);
      if(changed.length!==1)return json({error:"Another authorization attempt started"},409);
    }else{
      await rest(TABLE,{},"POST",record);
    }
    const url=new URL(AUTH);
    url.search=new URLSearchParams({response_type:"code",client_id:clientId,redirect_uri:callback,scope:SCOPE,state,code_challenge:b64(await digest(verifier)),code_challenge_method:"S256",grant_label:"Al Maskan ERP sandbox",external_id:external}).toString();
    return json({authorization_url:url.toString()});
  }catch{return req.method==="GET"?page("Sandbox authorization unavailable. Return to ERP.",503):json({error:"Sandbox authorization unavailable. Try again later."},503);}
});
