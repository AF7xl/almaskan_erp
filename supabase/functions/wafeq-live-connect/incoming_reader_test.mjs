import test from "node:test";
import assert from "node:assert/strict";
import {createIncomingReader} from "./incoming_reader.mjs";
import {createIncomingWorker} from "./incoming_worker.mjs";
import {webcrypto} from "node:crypto";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const scope={company:1,user:"ci"},g={company_id:1,attempt_id:"ci",taxpayer_id:"txpay_ci",grant_id:"tgr_ci",tin:"1990000001",buyer_trn:"199000000100003",scopes:["inbound:read","invoices:read","taxpayer:read"]},m={document_id:"inv_ci",direction:"inbound",status:"received",invoice_type_code:"380",currency:"AED",buyer_id:"0235:1990000001",seller_id:"0235:1990000002",invoice_number:"CI-001",total:"1050.00"};
test("requires inbound scope before any provider call",async()=>{
 const f=createIncomingReader({key:"pk_live_ci",loadGrant:async()=>({...g,scopes:["invoices:read"]}),ingest:async()=>assert.fail(),fetcher:async()=>assert.fail()});
 assert.equal((await f(scope)).status,"blocked");
});
test("retrieves exact inbound page, detail and XML; no send",async()=>{
 const calls=[];
 const f=createIncomingReader({key:"pk_live_ci",loadGrant:async()=>g,ingest:async(s,attempt,meta,xml)=>{assert.equal(s,scope);assert.equal(attempt,g.attempt_id);assert.equal(meta.document_id,m.document_id);assert.equal(xml,"<Invoice/>");return {status:"received_for_review"};},fetcher:async(url,opts)=>{calls.push({url,opts});return new Response(url.endsWith("/xml")?"<Invoice/>":JSON.stringify(url.includes("?")?{items:[m]}:m));}});
 const r=await f(scope);assert.equal(r.received,1);assert.equal(r.financial_posted,false);assert.equal(calls.length,3);assert.ok(calls.every(x=>x.opts.method==="GET"));assert.equal(calls[0].opts.headers["x-ae-grant-id"],g.grant_id);
});
test("outgoing or mismatched buyer never ingests",async()=>{
 for(const changed of [{direction:"outbound"},{buyer_id:"0235:1990000009"}]){
  const f=createIncomingReader({key:"pk_live_ci",loadGrant:async()=>g,ingest:async()=>assert.fail(),fetcher:async(url)=>new Response(JSON.stringify(url.includes("?")?{items:[m]}:{...m,...changed}))});
  const r=await f(scope);assert.equal(r.attention,1);
 }
});

test("scheduled inbound job requires secret, uses leased page and no caller scope",async()=>{
 const secret="a".repeat(48),u="11111111-1111-4111-8111-111111111111",attempt="22222222-2222-4222-8222-222222222222",lease="33333333-3333-4333-8333-333333333333",calls=[];
 const handler=createIncomingWorker({enabled:true,secret,key:"pk_live_ci",rpc:async(name,p)=>{
  calls.push(name);
  if(name==="erp_incoming_claim_sync")return {company_id:1,user_id:u,attempt_id:attempt,lease_token:lease,lease_until:new Date(Date.now()+120000).toISOString(),offset:0};
  assert.equal(p.p_lease,lease);
  if(name==="erp_incoming_sync_grant")return {...g,attempt_id:attempt};
  if(name==="erp_incoming_sync_ingest")return {status:"received_for_review"};
  if(name==="erp_incoming_finish_sync"){assert.equal(p.p_result.received,1);return {status:"page_checked"};}
  assert.fail(name);
 },fetcher:async(url,opts)=>{assert.equal(opts.method,"GET");if(url.includes("?"))assert.ok(url.includes("limit=1"));return new Response(url.endsWith("/xml")?"<Invoice/>":JSON.stringify(url.includes("?")?{items:[m]}:m));}});
 const req=(s,body="{}")=>new Request("https://example.com",{method:"POST",headers:{"x-erp-incoming-worker-secret":s},body});
 assert.equal((await handler(req("wrong"))).status,401);
 assert.equal((await handler(req(secret,'{"company_id":2}'))).status,400);assert.equal(calls.length,0);
 assert.deepEqual(await (await handler(req(secret))).json(),{status:"page_checked"});
 assert.ok(calls.includes("erp_incoming_sync_ingest"));
});
