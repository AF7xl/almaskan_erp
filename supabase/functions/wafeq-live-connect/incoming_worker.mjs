import {createIncomingReader} from "./incoming_reader.mjs";
const uuid=x=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(x);
const reply=(status,code=200)=>Response.json({status},{status:code,headers:{"Cache-Control":"no-store"}});
async function same(a,b){
 const e=new TextEncoder(),x=new Uint8Array(await crypto.subtle.digest("SHA-256",e.encode(a))),y=new Uint8Array(await crypto.subtle.digest("SHA-256",e.encode(b)));
 let n=0;for(let i=0;i<x.length;i++)n|=x[i]^y[i];return n===0;
}
export function createIncomingWorker({enabled,secret,key,rpc,approvedHost="",fetcher=fetch,now=()=>Date.now()}){
 return async req=>{
  if(req.method!=="POST")return reply("method_not_allowed",405);
  if(!enabled||!/^[A-Za-z0-9_-]{43,128}$/.test(secret??""))return reply("locked",503);
  const supplied=req.headers.get("x-erp-incoming-worker-secret")??"";
  if(supplied.length>128||!await same(supplied,secret))return reply("unauthorized",401);
  try{
   // Scheduler body must be exactly empty or a two-byte JSON object.
   if(req.body){const reader=req.body.getReader();let size=0,body="";try{while(true){const x=await reader.read();if(x.done)break;size+=x.value.byteLength;if(size>2){await reader.cancel();return reply("invalid_request",400);}body+=new TextDecoder().decode(x.value);}}finally{reader.releaseLock();}if(body!==""&&body!=="{}")return reply("invalid_request",400);}
   const j=await rpc("erp_incoming_claim_sync",{});
   if(j===null)return reply("idle");
   if(!j||!Number.isSafeInteger(j.company_id)||j.company_id<=0||!uuid(j.user_id)||!uuid(j.attempt_id)||!uuid(j.lease_token)||!Number.isSafeInteger(j.offset)||j.offset<0||j.offset>10000||!(Date.parse(j.lease_until)>now()+70000))return reply("lease_unconfirmed",409);
   const args={p_company:j.company_id,p_user:j.user_id,p_attempt:j.attempt_id,p_lease:j.lease_token};
   const read=createIncomingReader({key,approvedHost,pageSize:1,fetcher,loadGrant:()=>rpc("erp_incoming_sync_grant",args),ingest:(_s,_a,meta,xml)=>rpc("erp_incoming_sync_ingest",{...args,p_meta:meta,p_xml:xml})});
   const r=await read({company:j.company_id,user:j.user_id},j.offset);
   const result=await rpc("erp_incoming_finish_sync",{...args,p_result:r});
   return ["page_checked","needs_attention","unconfirmed","lease_lost"].includes(result?.status)?reply(result.status):reply("completion_unconfirmed",503);
  }catch{return reply("worker_unavailable",503);}
 };
}
