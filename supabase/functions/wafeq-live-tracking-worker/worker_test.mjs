import test from "node:test";
import assert from "node:assert/strict";
import {webcrypto} from "node:crypto";
import {createTrackingHandler} from "./worker.mjs";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const secret="x".repeat(48),id="11111111-1111-4111-8111-111111111111",lease="22222222-2222-4222-8222-222222222222";
const job={company_id:1,submission_id:id,lease_token:lease,lease_until:"2026-12-14T12:02:00Z",document_id:"inv_ci",taxpayer_id:"txpay_ci",grant_id:"tgr_ci"};
const request=(s=secret,body=null)=>new Request("https://example.com",{method:"POST",headers:{"x-erp-tracking-secret":s},body});
function setup(overrides={}){
 const calls=[];
 const h=createTrackingHandler({enabled:true,secret,key:"pk_live_fixture",now:()=>Date.parse("2026-12-14T12:00:00Z"),claim:async()=>{calls.push("claim");return job;},active:async()=>true,fetcher:async(url,options)=>{calls.push({url,options});return new Response(JSON.stringify({document_id:"inv_ci"}));},finish:async(j,http,raw,retry)=>{calls.push({j,http,raw,retry});return {status:"observed"};},...overrides});
 return {h,calls};
}
test("disabled, unauthorized, sandbox credential, and user-supplied body never claim",async()=>{
 for(const [over,req,code] of [[{enabled:false},request(),503],[{},request("bad"),401],[{key:"pk_test_fixture"},request(),503],[{},request(secret,'{"company_id":1}'),400]]){
   const {h,calls}=setup(over);assert.equal((await h(req)).status,code);assert.deepEqual(calls,[]);
 }
});
test("one GET with exact scoped grant and completion, no data exposed",async()=>{
 const {h,calls}=setup();const r=await h(request());assert.deepEqual(await r.json(),{status:"observed"});
 assert.equal(calls.length,3);assert.equal(calls[1].url,"https://api.wafeq.com/ae/v1/invoices/inv_ci");assert.equal(calls[1].options.method,"GET");assert.equal(calls[1].options.headers["x-ae-grant-id"],job.grant_id);
 assert.deepEqual(calls[2].raw,{document_id:"inv_ci"});
});
test("expired lease and changed authorization prevent provider calls",async()=>{
 const {h,calls}=setup({active:async()=>false});assert.equal((await h(request())).status,409);assert.deepEqual(calls,["claim"]);
 const n=setup({claim:async()=>({...job,lease_until:"2026-12-14T12:00:05Z"})});assert.equal((await n.h(request())).status,409);assert.deepEqual(n.calls,[]);
});
test("rate limit is recorded without any resend",async()=>{
 const {h,calls}=setup({fetcher:async()=>new Response("rate limited",{status:429,headers:{"Retry-After":"90"}})});
 await h(request());assert.equal(calls[1].http,429);assert.equal(calls[1].retry,90);assert.equal(calls[1].raw,null);
});
test("idle queue is harmless and oversized response cannot become an observation",async()=>{
 const i=setup({claim:async()=>null});assert.deepEqual(await (await i.h(request())).json(),{status:"idle"});
 const n=setup({fetcher:async()=>new Response("x".repeat(262145))});await n.h(request());assert.equal(n.calls[1].raw,null);
});

test("scheduled recovery only reads the original receipt and document; empty Cron JSON is permitted",async()=>{
 const calls=[],j={...job,idempotency_key:"erp-live-"+id+"-"+"a".repeat(64)};
 const {h}=setup({recovery:{claim:async()=>j,active:async()=>true,finish:async(_j,r,d)=>{assert.equal(r.http,202);assert.equal(d.http,200);return {status:"accepted"};}},fetcher:async(url,opts)=>{calls.push({url,opts});return new Response(JSON.stringify(url.endsWith("/receipt")?{document_id:"inv_ci",status:"queued"}:{document_id:"inv_ci"}),{status:url.endsWith("/receipt")?202:200});}});
 const res=await h(new Request("https://example.com",{method:"POST",headers:{"x-erp-tracking-secret":secret,"x-erp-worker-kind":"recovery"},body:"{}"}));
 assert.deepEqual(await res.json(),{status:"accepted"});assert.equal(calls.length,2);assert.ok(calls.every(x=>x.opts.method==="GET"));assert.equal(calls[0].opts.headers["Idempotency-Key"],j.idempotency_key);assert.equal(calls[1].url,"https://api.wafeq.com/ae/v1/invoices/inv_ci");
});

test("credit job recovers only by receipt and document GET",async()=>{
 const calls=[],j={...job,draft_id:id,status:"uncertain",idempotency_key:"erp-credit-"+id+"-"+"a".repeat(64)};
 const {h}=setup({credit:{claim:async()=>j,active:async()=>true,finish:async(_j,r,d)=>{assert.equal(r.http,202);assert.equal(d.http,200);return {status:"observed"};}},fetcher:async(url,opts)=>{calls.push({url,opts});return new Response(JSON.stringify(url.endsWith("/receipt")?{document_id:"inv_credit",status:"queued"}:{document_id:"inv_credit"}),{status:url.endsWith("/receipt")?202:200});}});
 const res=await h(new Request("https://example.com",{method:"POST",headers:{"x-erp-tracking-secret":secret,"x-erp-worker-kind":"credit"},body:"{}"}));
 assert.deepEqual(await res.json(),{status:"observed"});assert.equal(calls.length,2);assert.ok(calls.every(x=>x.opts.method==="GET"));assert.equal(calls[0].opts.headers["Idempotency-Key"],j.idempotency_key);assert.ok(calls[1].url.endsWith("/invoices/inv_credit"));
});

test("reported credit retrieves XML on a configured redirect without forwarding secrets",async()=>{
 const j={...job,draft_id:id,status:"accepted",document_id:"inv_credit",idempotency_key:"erp-credit-"+id+"-"+"a".repeat(64)},calls=[];
 const {h}=setup({xmlDownloadHost:"files.example.com",credit:{claim:async()=>j,active:async()=>true,finish:async(_j,_r,d,_retry,e)=>{assert.equal(d.http,200);assert.equal(e.xml,"<CreditNote/>");assert.match(e.sha,/^[a-f0-9]{64}$/);return {status:"observed"};}},fetcher:async(url,opts)=>{
  calls.push({url,opts});
  if(url.endsWith("/xml"))return new Response(null,{status:302,headers:{Location:"https://files.example.com/credit.xml"}});
  if(url==="https://files.example.com/credit.xml")return new Response("<CreditNote/>");
  return new Response(JSON.stringify({document_id:"inv_credit",invoice_type_code:"381",delivery_status:"delivered_confirmed",tdd_status:"reported"}));
 }});
 const r=await h(new Request("https://example.com",{method:"POST",headers:{"x-erp-tracking-secret":secret,"x-erp-worker-kind":"credit"},body:"{}"}));
 assert.equal(r.status,200);assert.equal(calls.length,3);assert.equal(calls[2].opts.headers.Authorization,undefined);assert.equal(calls[2].opts.headers["x-ae-grant-id"],undefined);assert.ok(calls.every(x=>x.opts.method==="GET"));
});
test("unapproved XML redirect or unsafe XML never becomes evidence",async()=>{
 const j={...job,draft_id:id,status:"accepted",document_id:"inv_credit",idempotency_key:"erp-credit-"+id+"-"+"a".repeat(64)};
 for(const xmlReply of [()=>new Response(null,{status:302,headers:{Location:"https://other.example.com/file.xml"}}),()=>new Response("<!DOCTYPE x><CreditNote/>")]){
  const {h}=setup({credit:{claim:async()=>j,active:async()=>true,finish:async(_j,_r,_d,_retry,e)=>{assert.equal(e,null);return {status:"observed"};}},fetcher:async(url)=>url.endsWith("/xml")?xmlReply():new Response(JSON.stringify({document_id:"inv_credit",invoice_type_code:"381",delivery_status:"delivered_confirmed",tdd_status:"reported"}))});
  const r=await h(new Request("https://example.com",{method:"POST",headers:{"x-erp-tracking-secret":secret,"x-erp-worker-kind":"credit"},body:"{}"}));
  assert.equal(r.status,200);
 }
});

test("authenticated worker failures emit only fixed incident categories",async()=>{
 const incidents=[];
 const x=setup({claim:async()=>{throw Error("private company secret");},incident:(...fields)=>incidents.push(fields)});
 assert.equal((await x.h(request("bad"))).status,401);
 assert.equal(incidents.length,0);
 assert.deepEqual(await (await x.h(request())).json(),{status:"worker_unavailable"});
 assert.deepEqual(incidents,[["tracking","storage_unavailable"]]);
 const y=setup({finish:async()=>null,incident:(...fields)=>incidents.push(fields)});
 assert.deepEqual(await (await y.h(request())).json(),{status:"completion_unconfirmed"});
 assert.deepEqual(incidents[1],["tracking","completion_unconfirmed"]);
 const z=setup({claim:async()=>null,incident:()=>{throw Error("must not notify");}});
 assert.deepEqual(await (await z.h(request())).json(),{status:"idle"});
 const w=setup({claim:async()=>{throw Error("storage");},incident:()=>{throw Error("telemetry error");}});
 assert.deepEqual(await (await w.h(request())).json(),{status:"worker_unavailable"});
});
test("recovery and credit failure categories use fixed worker kinds",async()=>{
 const incidents=[];
 const {h}=setup({recovery:{claim:async()=>{throw Error("failure");}},
  credit:{claim:async()=>{throw Error("failure");}},incident:(...fields)=>incidents.push(fields)});
 for(const kind of ["recovery","credit"]){
  const req=new Request("https://example.com",{method:"POST",headers:{"x-erp-tracking-secret":secret,"x-erp-worker-kind":kind},body:"{}"});
  assert.equal((await h(req)).status,503);
 }
 assert.deepEqual(incidents,[["recovery","storage_unavailable"],["credit","storage_unavailable"]]);
});
