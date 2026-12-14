// GET-only bounded discovery. Candidate response shape is intentionally strict;
// real response schema and redirect host must be verified in authorized pilot.
import {validLiveKey} from "./live_identity.mjs";
const object=v=>v!==null&&typeof v==="object"&&!Array.isArray(v);
const id=v=>typeof v==="string"&&/^inv_[A-Za-z0-9_-]{1,100}$/.test(v);
const validGrant=g=>object(g)&&Number.isSafeInteger(g.company_id)&&g.company_id>0&&/^txpay_[A-Za-z0-9_-]{1,100}$/.test(g.taxpayer_id??"")&&/^tgr_[A-Za-z0-9_-]{1,100}$/.test(g.grant_id??"")&&/^1[0-9]{9}$/.test(g.tin??"")&&/^1[0-9]{12}03$/.test(g.buyer_trn??"")&&g.buyer_trn.slice(0,10)===g.tin&&JSON.stringify(g.scopes)===JSON.stringify(["inbound:read","invoices:read","taxpayer:read"]);
async function bounded(r,max){
 if(!r.body||Number(r.headers.get("content-length")??0)>max){await r.body?.cancel();throw Error("response unavailable");}
 const reader=r.body.getReader(),parts=[];let size=0;
 try{while(true){const x=await reader.read();if(x.done)break;size+=x.value.byteLength;if(size>max){await reader.cancel();throw Error("response too large");}parts.push(x.value);}}finally{reader.releaseLock();}
 const bytes=new Uint8Array(size);let offset=0;for(const p of parts){bytes.set(p,offset);offset+=p.length;}
 return new TextDecoder("utf-8",{fatal:true,ignoreBOM:true}).decode(bytes);
}
export function createIncomingReader({key,loadGrant,ingest,fetcher=fetch,approvedHost="",pageSize=5}){
 if(!validLiveKey(key)||![1,5].includes(pageSize))throw Error("Incoming reader unavailable");
 return async(scope,offset=0)=>{
  const blocked=reason=>({status:"blocked",reason,financial_posted:false});
  try{
   if(!Number.isSafeInteger(offset)||offset<0||offset>10000)return blocked("invalid_offset");
   const g=await loadGrant(scope);
   if(!validGrant(g)||g.company_id!==scope.company)return blocked("incoming_release_locked");
   const fresh=async()=>JSON.stringify(await loadGrant(scope))===JSON.stringify(g);
   const headers={Authorization:"Api-Key "+key,"x-ae-taxpayer-id":g.taxpayer_id,"x-ae-grant-id":g.grant_id,Accept:"application/json"};
   const get=async(path)=>fetcher("https://api.wafeq.com/ae/v1"+path,{method:"GET",headers,redirect:"error",signal:AbortSignal.timeout(10000)});
   const r=await get("/invoices?direction=inbound&limit="+pageSize+"&offset="+offset);
   if(r.status!==200){await r.body?.cancel();return blocked("provider_read_unavailable");}
   const raw=JSON.parse(await bounded(r,262144));
   const rows=Array.isArray(raw)?raw:raw?.items;
   if(!Array.isArray(rows)||rows.length>pageSize||rows.some(x=>!object(x)||!id(x.document_id)||x.direction!=="inbound")||new Set(rows.map(x=>x.document_id)).size!==rows.length)return blocked("list_contract_unconfirmed");
   const results={received:0,duplicates:0,attention:0};
   for(const entry of rows){
    if(!await fresh())return {...blocked("authorization_changed"),...results};
    const detail=await get("/invoices/"+encodeURIComponent(entry.document_id));
    if(detail.status!==200){await detail.body?.cancel();results.attention++;continue;}
    const j=JSON.parse(await bounded(detail,262144)),m=j.document??j;
    if(!object(m)||m.document_id!==entry.document_id||m.direction!=="inbound"||m.status!=="received"||m.invoice_type_code!=="380"||m.currency!=="AED"||m.buyer_id!=="0235:"+g.tin||typeof m.invoice_number!=="string"||!/^0235:1[0-9]{9}$/.test(m.seller_id??"")||!/^[0-9]{1,10}(\.[0-9]{1,2})?$/.test(String(m.total??""))){results.attention++;continue;}
    if(!await fresh())return {...blocked("authorization_changed"),...results};
    const path="https://api.wafeq.com/ae/v1/invoices/"+encodeURIComponent(entry.document_id)+"/xml",accept="application/xml, text/xml, application/octet-stream";
    let x=await fetcher(path,{method:"GET",headers:{...headers,Accept:accept},redirect:"manual",signal:AbortSignal.timeout(10000)});
    if([301,302,303,307,308].includes(x.status)){
     const loc=x.headers.get("location");await x.body?.cancel();if(!loc){results.attention++;continue;}
     const u=new URL(loc,path);
     if(u.protocol!=="https:"||u.username||u.password||u.port||!approvedHost||u.hostname!==approvedHost){results.attention++;continue;}
     x=await fetcher(u.toString(),{method:"GET",headers:{Accept:accept},redirect:"error",signal:AbortSignal.timeout(10000)});
    }
    if(x.status!==200){await x.body?.cancel();results.attention++;continue;}
    const xml=await bounded(x,200000);
    if(!xml.trimStart().startsWith("<")||/<!\s*(DOCTYPE|ENTITY)/i.test(xml)){results.attention++;continue;}
    if(!await fresh())return {...blocked("authorization_changed"),...results};
    const saved=await ingest(scope,g.attempt_id,{document_id:m.document_id,status:m.status,invoice_type_code:m.invoice_type_code,currency:m.currency,buyer_id:m.buyer_id,seller_id:m.seller_id,invoice_number:m.invoice_number,total:String(m.total)},xml);
    if(saved?.status==="received_for_review")results.received++;else if(saved?.status==="already_received")results.duplicates++;else results.attention++;
   }
   return {status:"page_checked",...results,more_possible:rows.length===pageSize,next_offset:offset+rows.length,financial_posted:false};
  }catch{return blocked("incoming_read_unconfirmed");}
 };
}
