import test from "node:test";
import assert from "node:assert/strict";
import {webcrypto} from "node:crypto";
import {bodyHash,originalKey} from "./live_submission_machine.mjs";
import {createLiveProvider,inspectPayload,validationResult,matchProviderDocument} from "./live_provider.mjs";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const invoice="11111111-1111-4111-8111-111111111111",attempt="22222222-2222-4222-8222-222222222222",recipient="0235:1990000002";
const payload=JSON.stringify({source_id:invoice,invoice_number:"CI-001",currency:"AED",issue_date:"2026-12-14",due_date:"2027-01-13",customer:{id:recipient,vat_number:"199000000200003"},line_items:[{description:"Fictional service",quantity:1,unit_code:"E48",unit_price:1234.57,tax_category:"S",tax_percent:5}]});
const sha=await bodyHash(payload);
const record={company_id:1,invoice_id:invoice,connection_attempt_id:attempt,taxpayer_id:"txpay_ci",grant_id:"tgr_ci",payload,payload_sha256:sha,idempotency_key:originalKey(invoice,sha),net_fils:123457,vat_fils:6173,total_fils:129630,status:"submitting"};
const grant={active:true,environment:"live",company_id:1,connection_attempt_id:attempt,taxpayer_id:record.taxpayer_id,grant_id:record.grant_id,scopes:["invoices:read","invoices:write","taxpayer:read"]};
const valid={valid:true,invoice_id:"CI-001",invoice_type_code:"380",profile_execution_id:"00000000",effective_recipient_id:recipient,route:"delivery",errors:[],warnings:[]};
function setup({g=grant,allow=true,raw=valid}={}){
 const calls=[];
 const provider=createLiveProvider({key:"pk_live_fixture",releaseGate:async()=>allow,resolveGrant:async()=>g,fetcher:async(url,options)=>{calls.push({url,...options});return new Response(JSON.stringify(raw),{status:200});}});
 return {provider,calls};
}
test("validation sends exact bytes only to non-transmitting endpoint with scoped live grant",async()=>{
 const {provider,calls}=setup();assert.equal((await provider.validate(record)).status,"validated");
 assert.equal(calls.length,1);assert.equal(calls[0].url,"https://api.wafeq.com/ae/v1/invoices/validate");assert.equal(calls[0].body,payload);assert.equal(calls[0].headers["x-ae-grant-id"],grant.grant_id);
});
test("locked, sandbox, revoked, read-only or foreign grants and changed totals cannot call provider",async()=>{
 for(const config of [{allow:false},{g:{...grant,active:false}},{g:{...grant,environment:"sandbox"}},{g:{...grant,scopes:["invoices:read","taxpayer:read"]}},{g:{...grant,company_id:2}},{g:{...grant,grant_id:"tgr_other"}}]){
   const {provider,calls}=setup(config);assert.notEqual((await provider.validate(record)).status,"validated");assert.equal(calls.length,0);
 }
 const {provider,calls}=setup();assert.equal((await provider.validate({...record,total_fils:1})).status,"blocked");assert.equal(calls.length,0);
 assert.throws(()=>createLiveProvider({key:"pk_test_fixture",releaseGate:async()=>true,resolveGrant:async()=>grant}));
});
test("warnings, recipient mismatch, special tax flags and reporting-only routes block approval",async()=>{
 const expected=await inspectPayload(record);
 for(const patch of [{valid:false},{warnings:[{}]},{route:"reporting_only"},{route:"unconfirmed"},{effective_recipient_id:"0235:1990000003"},{profile_execution_id:"00000001"},{invoice_type_code:"480"},{invoice_id:"OTHER"}])assert.notEqual(validationResult(200,{...valid,...patch},expected).status,"validated");
});
test("send requires claimed state; receipt is a GET with unchanged idempotency key",async()=>{
 const {provider,calls}=setup();await provider.submit({...record,status:"reserved"});assert.equal(calls.length,0);
 await provider.submit(record);await provider.receipt({...record,status:"uncertain"});
 assert.equal(calls[0].method,"POST");assert.equal(calls[0].url,"https://api.wafeq.com/ae/v1/invoices");
 assert.equal(calls[1].method,"GET");assert.equal(calls[1].url,"https://api.wafeq.com/ae/v1/submissions/receipt");
 assert.equal(calls[0].headers.Prefer,"respond-async");assert.equal(calls[1].headers.Prefer,undefined);
 assert.equal(calls[0].headers["Idempotency-Key"],record.idempotency_key);assert.equal(calls[1].headers["Idempotency-Key"],record.idempotency_key);
});
test("recovery requires original document identity, tax type, recipient and total",async()=>{
 const expected=await inspectPayload(record),d={document_id:"inv_ci",source_id:invoice,invoice_number:"CI-001",currency:"AED",total:"1296.30",invoice_type_code:"380",recipient_id:recipient};
 assert.equal(matchProviderDocument(d,expected,"inv_ci"),true);
 for(const patch of [{source_id:null},{invoice_number:"OTHER"},{total:"1296.31"},{currency:"USD"},{recipient_id:"0235:1990000003"},{invoice_type_code:"480"},{id:"inv_other"}])assert.equal(matchProviderDocument({...d,...patch},expected,"inv_ci"),false);
});
