import test from "node:test";
import assert from "node:assert/strict";
import {webcrypto} from "node:crypto";
import {bodyHash} from "./live_submission_machine.mjs";
import {customerStatus,observeLiveDocument,newerObservation,nextCheckMs,trackOnce} from "./live_tracking.mjs";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const invoice="11111111-1111-4111-8111-111111111111",attempt="22222222-2222-4222-8222-222222222222",recipient="0235:1990000002";
const payload=JSON.stringify({source_id:invoice,invoice_number:"CI-001",currency:"AED",issue_date:"2026-12-14",due_date:"2027-01-13",customer:{id:recipient,vat_number:"199000000200003"},line_items:[{description:"Fictional service",quantity:1,unit_code:"E48",unit_price:1234.57,tax_category:"S",tax_percent:5}]});
const record={id:attempt,company_id:1,invoice_id:invoice,connection_attempt_id:attempt,payload,payload_sha256:await bodyHash(payload),net_fils:123457,vat_fils:6173,total_fils:129630,status:"accepted",document_id:"inv_ci"};
const raw={document_id:"inv_ci",source_id:invoice,invoice_number:"CI-001",currency:"AED",total:"1296.30",invoice_type_code:"380",recipient_id:recipient,delivery_status:"delivered_confirmed",tdd_status:"reported"};
const now="2026-12-14T12:00:00Z";
test("delivery and FTA reporting are independent; failures override success",()=>{
 assert.equal(customerStatus("sent","reported"),"reported_delivery_pending");
 assert.equal(customerStatus("delivered_confirmed","reporting"),"delivered_reporting_pending");
 assert.equal(customerStatus("delivered_confirmed","reported"),"delivered_and_reported");
 assert.equal(customerStatus("delivered_confirmed","withdrawn"),"needs_attention");
 assert.equal(customerStatus("failed","reported"),"needs_attention");
 assert.equal(customerStatus("not_applicable","reported"),"reported_only");
});
test("only independently matched live accepted records can establish status",async()=>{
 assert.equal((await observeLiveDocument(record,200,raw,now)).customer_status,"delivered_and_reported");
 for(const patch of [{source_id:null},{total:"1296.31"},{document_id:"inv_other"},{tdd_status:"UNKNOWN"},{delivery_status:"UNKNOWN"}])assert.equal(await observeLiveDocument(record,200,{...raw,...patch},now),null);
 assert.equal(await observeLiveDocument(record,503,raw,now),null);
 assert.equal(await observeLiveDocument({...record,status:"uncertain"},200,raw,now),null);
});
test("older or cross-document observations cannot overwrite a newer one; later withdrawal can",async()=>{
 const latest=await observeLiveDocument(record,200,raw,now);
 const withdrawal=await observeLiveDocument(record,200,{...raw,tdd_status:"withdrawn"},"2026-12-14T12:01:00Z");
 assert.equal(newerObservation(latest,withdrawal),withdrawal);
 assert.equal(newerObservation(withdrawal,latest),withdrawal);
 assert.equal(newerObservation(latest,{...withdrawal,document_id:"inv_other"}),latest);
});
test("bounded retries, rate limits and later reconciliation",()=>{
 assert.equal(nextCheckMs({failures:100}),3600000);
 assert.equal(nextCheckMs({http:429,retryAfterSeconds:90}),90000);
 assert.equal(nextCheckMs({observation:{customer_status:"delivered_and_reported"}}),86400000);
});
test("one leased read, no overwrite on failed read, no work if release gate is closed",async()=>{
 const calls=[];let claimed=false;
 const deps={gate:async()=>true,claim:async()=>{if(claimed)return null;claimed=true;return {failures:0};},read:async()=>{calls.push("GET");return {http:200,body:raw};},save:async()=>{calls.push("save");return true;},reschedule:async()=>{calls.push("schedule");return true;},clock:()=>now};
 assert.equal((await trackOnce(record,{...deps,gate:async()=>false})).status,"blocked");assert.deepEqual(calls,[]);
 const results=await Promise.all([trackOnce(record,deps),trackOnce(record,deps)]);
 assert.deepEqual(results.map(r=>r.status).sort(),["not_claimed","observed"]);assert.deepEqual(calls,["GET","save","schedule"]);
 claimed=false;calls.length=0;
 assert.equal((await trackOnce(record,{...deps,read:async()=>({http:503})})).status,"unconfirmed");assert.deepEqual(calls,["schedule"]);
});
