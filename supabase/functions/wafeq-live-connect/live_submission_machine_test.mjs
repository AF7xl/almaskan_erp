import test from "node:test";
import assert from "node:assert/strict";
import {webcrypto} from "node:crypto";
import {bodyHash,originalKey,acceptance,submitReserved,recoverReserved} from "./live_submission_machine.mjs";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const invoice="11111111-1111-4111-8111-111111111111",id="22222222-2222-4222-8222-222222222222";
const payload=JSON.stringify({source_id:invoice,invoice_number:"FICTIONAL",currency:"AED"});
const sha=await bodyHash(payload);
const reservation={id,company_id:1,invoice_id:invoice,draft_id:id,source_version:1,evidence_sha256:"a".repeat(64),payload,payload_sha256:sha,idempotency_key:originalKey(invoice,sha),connection_attempt_id:id,taxpayer_id:"txpay_test",grant_id:"tgr_test",approved_by:id,approved_at:"2026-12-14T10:01:00Z",validated_at:"2026-12-14T10:00:00Z",status:"reserved"};
const accepted={http:202,body:{document_id:"inv_fixture",status:"queued"}};
function mock({allow=true,reply=accepted,throwSend=false}={}){
 let current={...reservation},sends=0,claims=0;
 return {get current(){return current;},get sends(){return sends;},get claims(){return claims;},gate:async()=>allow,claim:async r=>{
   if(current.status!=="reserved"||r.id!==current.id)return null;
   claims++;current={...current,status:"submitting"};return {...current};
 },send:async r=>{sends++;assert.equal(r.key,reservation.idempotency_key);assert.equal(r.body,payload);if(throwSend)throw Error("timeout");return reply;},finish:async(r,patch)=>{
   if(current.status!==r.status)return false;
   current={...current,...patch};return true;
 }};
}
test("release lock and changed bytes make no claim or provider call",async()=>{
 const m=mock({allow:false});assert.equal((await submitReserved(reservation,m)).status,"blocked");assert.equal(m.claims,0);assert.equal(m.sends,0);
 const n=mock();assert.equal((await submitReserved({...reservation,payload:payload+" "},n)).status,"blocked");assert.equal(n.claims,0);
});
test("two simultaneous confirmations claim once and send the exact validated bytes once",async()=>{
 const m=mock();const results=await Promise.all([submitReserved(reservation,m),submitReserved(reservation,m)]);
 assert.equal(m.sends,1);assert.equal(m.claims,1);assert.deepEqual(results.map(x=>x.status).sort(),["accepted","not_claimed"]);
 assert.equal(m.current.document_id,"inv_fixture");
});
test("timeout and unconfirmed receipts never permit a second submission",async()=>{
 const m=mock({throwSend:true});assert.equal((await submitReserved(reservation,m)).status,"uncertain");
 assert.equal((await submitReserved(m.current,m)).status,"blocked");
 assert.equal((await recoverReserved(m.current,{...m,receipt:async()=>({http:404}),document:async()=>{throw Error("unexpected");},match:async()=>false})).status,"uncertain");
 assert.equal(m.sends,1);
});
test("recover only when original receipt and independent document match",async()=>{
 const m=mock({throwSend:true});await submitReserved(reservation,m);
 const deps={...m,receipt:async key=>{assert.equal(key,reservation.idempotency_key);return accepted;},document:async id=>({id}),match:async()=>false};
 assert.equal((await recoverReserved(m.current,deps)).status,"uncertain");
 assert.equal((await recoverReserved(m.current,{...deps,match:async(d,r,id)=>d.id===id&&r.invoice_id===invoice})).status,"accepted");
 assert.equal(m.sends,1);
});
test("invalid or rejected acceptance is not a provider document",()=>{
 assert.equal(acceptance(200,{success:false,status:"failed",document_id:"inv_fixture"}),null);
 assert.equal(acceptance(202,{status:"queued",document_id:"../invalid"}),null);
 assert.equal(acceptance(409,accepted.body),null);
});
