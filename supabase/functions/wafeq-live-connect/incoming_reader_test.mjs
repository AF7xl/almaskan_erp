import test from "node:test";
import assert from "node:assert/strict";
import {createIncomingReader} from "./incoming_reader.mjs";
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
