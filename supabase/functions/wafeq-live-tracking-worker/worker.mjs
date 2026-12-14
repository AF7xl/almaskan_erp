// One read-only status lookup per authenticated scheduler invocation.
// No submit, validate, retry-send, or arbitrary URL is implemented.
const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(v);
const pref=(v,p)=>typeof v==="string"&&new RegExp("^"+p+"[A-Za-z0-9_-]{1,100}$").test(v);
const validJob=j=>!!j&&Number.isSafeInteger(j.company_id)&&j.company_id>0&&uuid(j.submission_id)&&uuid(j.lease_token)&&pref(j.document_id,"inv_")&&pref(j.taxpayer_id,"txpay_")&&pref(j.grant_id,"tgr_");
const json=(body,status=200)=>Response.json(body,{status,headers:{"Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}});
async function secureEqual(a,b){
 const enc=new TextEncoder();
 const x=new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(a)));
 const y=new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(b)));
 let diff=0;for(let i=0;i<x.length;i++)diff|=x[i]^y[i];return diff===0;
}
async function limitedJson(response){
 if(!response.body)return null;
 const reader=response.body.getReader();let chunks=[],size=0;
 try{
   while(true){
     const {done,value}=await reader.read();if(done)break;
     size+=value.byteLength;if(size>262144){await reader.cancel();return null;}chunks.push(value);
   }
   const bytes=new Uint8Array(size);let offset=0;for(const c of chunks){bytes.set(c,offset);offset+=c.byteLength;}
   return JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(bytes));
 }catch{return null;}finally{reader.releaseLock();}
}
export function createTrackingHandler({enabled,secret,key,claim,active,finish,recovery=null,credit=null,fetcher=fetch,now=()=>Date.now()}){
 return async req=>{
   if(req.method!=="POST")return json({status:"method_not_allowed"},405);
   if(!enabled||typeof secret!=="string"||!/^[A-Za-z0-9_-]{43,128}$/.test(secret)||typeof key!=="string"||!/^pk_live_[A-Za-z0-9_-]+$/.test(key))return json({status:"locked"},503);
   const presented=req.headers.get("x-erp-tracking-secret")??"";
   if(presented.length>128||!await secureEqual(presented,secret))return json({status:"unauthorized"},401);
   // No company or document identifier is taken from a caller.
   if(req.body!==null){
     const body=await limitedJson(new Response(req.body));
     if(!body||Array.isArray(body)||typeof body!=="object"||Object.keys(body).length!==0)return json({status:"invalid_request"},400);
   }
   const kind=req.headers.get("x-erp-worker-kind")??"tracking";
   if(!["tracking","recovery","credit"].includes(kind))return json({status:"invalid_request"},400);
   if(kind==="credit"){
     if(!credit)return json({status:"locked"},503);
     try{
       const j=await credit.claim();
       if(j===null)return json({status:"idle"});
       if(!j||!Number.isSafeInteger(j.company_id)||j.company_id<=0||!uuid(j.draft_id)||!uuid(j.lease_token)||!pref(j.taxpayer_id,"txpay_")||!pref(j.grant_id,"tgr_")||!["submitting","uncertain","accepted"].includes(j.status)||!new RegExp("^erp-credit-"+j.draft_id+"-[a-f0-9]{64}$").test(j.idempotency_key??"")||!Number.isFinite(Date.parse(j.lease_until))||Date.parse(j.lease_until)<=now()+40000||await credit.active(j)!==true)return json({status:"lease_unconfirmed"},409);
       const headers={Authorization:"Api-Key "+key,"x-ae-taxpayer-id":j.taxpayer_id,"x-ae-grant-id":j.grant_id,Accept:"application/json"};
       const get=async(path,h)=>{
         try{
           const r=await fetcher("https://api.wafeq.com/ae/v1"+path,{method:"GET",headers:h,redirect:"error",signal:AbortSignal.timeout(15000)});
           const hint=r.headers.get("Retry-After"),retry=r.status===429&&hint!==null&&/^[0-9]{1,9}$/.test(hint)?Math.min(86400,Number(hint)):null;
           if([200,202].includes(r.status))return {http:r.status,body:await limitedJson(r),retry};
           await r.body?.cancel();return {http:r.status,body:null,retry};
         }catch{return {http:0,body:null,retry:null};}
       };
       const empty={http:0,body:null,retry:null};
       let receipt=empty,document=empty,doc=j.document_id;
       if(j.status!=="accepted"){
         receipt=await get("/submissions/receipt",{...headers,"Idempotency-Key":j.idempotency_key});
         const b=receipt.body;doc=b&&b.success!==false&&pref(b.document_id,"inv_")&&((receipt.http===202&&b.status==="queued")||(receipt.http===200&&["delivered","failed"].includes(b.status)))?b.document_id:null;
       }
       if(pref(doc,"inv_")&&await credit.active(j)===true)document=await get("/invoices/"+encodeURIComponent(doc),headers);
       const saved=await credit.finish(j,receipt,document,Math.max(receipt.retry??0,document.retry??0));
       return ["observed","unconfirmed","lease_lost","authorization_changed"].includes(saved?.status)?json({status:saved.status}):json({status:"completion_unconfirmed"},503);
     }catch{return json({status:"worker_unavailable"},503);}
   }
   if(kind==="recovery"){
     if(!recovery)return json({status:"locked"},503);
     try{
       const j=await recovery.claim();
       if(j===null)return json({status:"idle"});
       if(!j||!Number.isSafeInteger(j.company_id)||j.company_id<=0||!uuid(j.submission_id)||!uuid(j.lease_token)||!pref(j.taxpayer_id,"txpay_")||!pref(j.grant_id,"tgr_")||!/^erp-live-[a-f0-9-]{36}-[a-f0-9]{64}$/.test(j.idempotency_key??"")||!Number.isFinite(Date.parse(j.lease_until))||Date.parse(j.lease_until)<=now()+40000||await recovery.active(j)!==true)return json({status:"lease_unconfirmed"},409);
       const headers={Authorization:"Api-Key "+key,"x-ae-taxpayer-id":j.taxpayer_id,"x-ae-grant-id":j.grant_id,Accept:"application/json"};
       const get=async(path,h)=>{
         try{
           const res=await fetcher("https://api.wafeq.com/ae/v1"+path,{method:"GET",headers:h,redirect:"error",signal:AbortSignal.timeout(15000)});
           const hint=res.headers.get("Retry-After"),retry=res.status===429&&hint!==null&&/^[0-9]{1,9}$/.test(hint)?Math.min(86400,Number(hint)):null;
           if([200,202].includes(res.status))return {http:res.status,body:await limitedJson(res),retry};
           await res.body?.cancel();return {http:res.status,body:null,retry};
         }catch{return {http:0,body:null,retry:null};}
       };
       const receipt=await get("/submissions/receipt",{...headers,"Idempotency-Key":j.idempotency_key});
       let document={http:0,body:null,retry:null};
       const b=receipt.body;
       if(b&&b.success!==false&&pref(b.document_id,"inv_")&&((receipt.http===202&&["queued","reporting_only"].includes(b.status))||(receipt.http===200&&["delivered","failed"].includes(b.status)))&&await recovery.active(j)===true){
         document=await get("/invoices/"+encodeURIComponent(b.document_id),headers);
       }
       const saved=await recovery.finish(j,receipt,document,Math.max(receipt.retry??0,document.retry??0));
       return ["accepted","already_accepted","unconfirmed","lease_lost","authorization_changed"].includes(saved?.status)?json({status:saved.status}):json({status:"completion_unconfirmed"},503);
     }catch{return json({status:"worker_unavailable"},503);}
   }
   try{
     const job=await claim();
     if(job===null)return json({status:"idle"});
     if(!validJob(job)||!Number.isFinite(Date.parse(job.lease_until))||Date.parse(job.lease_until)<=now()+20000||await active(job)!==true)return json({status:"lease_unconfirmed"},409);
     let http=0,raw=null,retry=null;
     try{
       const response=await fetcher("https://api.wafeq.com/ae/v1/invoices/"+encodeURIComponent(job.document_id),{method:"GET",redirect:"error",signal:AbortSignal.timeout(15000),headers:{Authorization:"Api-Key "+key,"x-ae-taxpayer-id":job.taxpayer_id,"x-ae-grant-id":job.grant_id,Accept:"application/json"}});
       http=response.status;
       const hint=response.headers.get("Retry-After");
       if(http===429&&hint!==null&&/^[0-9]{1,9}$/.test(hint))retry=Math.min(86400,Number(hint));
       if(http===200)raw=await limitedJson(response);else await response.body?.cancel();
     }catch{http=0;raw=null;}
     // SQL independently validates identity and totals and atomically appends
     // observation + schedules retry. No provider data returned to caller.
     const saved=await finish(job,http,raw,retry);
     if(!["observed","unconfirmed","lease_lost","authorization_changed"].includes(saved?.status))return json({status:"completion_unconfirmed"},503);
     return json({status:saved.status});
   }catch{return json({status:"worker_unavailable"},503);}
 };
}
