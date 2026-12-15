import test from "node:test";
import assert from "node:assert/strict";
import {webcrypto} from "node:crypto";
import {bodyHash,originalKey} from "./live_submission_machine.mjs";
import {createLiveWorkflow} from "./live_workflow.mjs";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const id=n=>"11111111-1111-4111-8111-"+String(n).padStart(12,"0");
const scope={company:1,user:id(1)},draftId=id(2),invoice=id(3),attempt=id(4),validation=id(5),submission=id(6),recipient="0235:1990000002";
const payload=JSON.stringify({source_id:invoice,invoice_number:"CI-001",currency:"AED",issue_date:"2026-12-14",due_date:"2027-01-13",customer:{id:recipient,vat_number:"199000000200003"},line_items:[{description:"Fictional",quantity:1,unit_code:"E48",unit_price:1234.57,tax_category:"S",tax_percent:5}]});
const hash=await bodyHash(payload);
const d={company_id:1,draft_id:draftId,invoice_id:invoice,source_version:1,evidence_sha256:"a".repeat(64),connection_attempt_id:attempt,taxpayer_id:"txpay_ci",grant_id:"tgr_ci",payload,payload_sha256:hash,net_fils:123457,vat_fils:6173,total_fils:129630};
const response={valid:true,invoice_id:"CI-001",invoice_type_code:"380",profile_execution_id:"00000000",effective_recipient_id:recipient,route:"delivery",errors:[],warnings:[]};
function setup({release=true,review=true,timeout=false,mismatch=false,badReceipt=null}={}){
 let v=null,r=null,claims=0;
 const calls=[];
 const rpc=async(name,p)=>{
  if(name==="erp_live_submission_release_enabled")return release;
  if(name==="erp_live_load_workflow_record"){
   if(p.p_company!==1||p.p_user!==scope.user)return null;
   return p.p_kind==="draft"&&p.p_id===draftId?{...d}:p.p_kind==="validation"&&p.p_id===validation?v:p.p_kind==="submission"&&p.p_id===submission?r:null;
  }
  if(name==="erp_live_store_validation"){assert.equal(p.p_payload,payload);assert.equal(p.p_hash,hash);v={...d,validation_id:validation};return validation;}
  if(name==="erp_live_confirm_and_reserve"){assert.equal(p.p_hash,hash);if(!r)r={...d,id:submission,validation_id:validation,approved_by:scope.user,validated_at:"2026-12-14T10:00:00Z",approved_at:"2026-12-14T10:01:00Z",idempotency_key:originalKey(invoice,hash),status:"reserved"};return submission;}
  if(name==="erp_live_claim_submission"){if(r.status!=="reserved")return null;claims++;r={...r,status:"submitting"};return {...r};}
  if(name==="erp_live_finish_submission"){if(r.status!==p.p_expected)return false;r={...r,status:p.p_next,document_id:p.p_document,submission_status:p.p_submission};return true;}
  throw Error("unexpected RPC "+name);
 };
 const fetcher=async(url,opts)=>{
  calls.push({url,method:opts.method,body:opts.body,headers:opts.headers});
  if(url.endsWith("/validate"))return new Response(JSON.stringify(response),{status:200});
  if(opts.method==="POST"){if(timeout)throw Error("fictional timeout");if(badReceipt!==null)return new Response(badReceipt,{status:202});return new Response(JSON.stringify({document_id:"inv_ci",status:"queued"}),{status:202});}
  if(url.endsWith("/receipt"))return new Response(JSON.stringify({document_id:"inv_ci",status:"queued"}),{status:202});
  return new Response(JSON.stringify({document_id:"inv_ci",source_id:invoice,invoice_number:"CI-001",currency:"AED",total:mismatch?"1296.31":"1296.30",invoice_type_code:"380",recipient_id:recipient}),{status:200});
 };
 const w=createLiveWorkflow({rpc,key:"pk_live_fixture",fetcher,resolveGrant:async()=>({active:true,environment:"live",company_id:1,connection_attempt_id:attempt,taxpayer_id:d.taxpayer_id,grant_id:d.grant_id,scopes:["invoices:read","invoices:write","taxpayer:read"]}),verifyFresh:async()=>review,verifyRecovery:async()=>true});
 return {w,calls,get claims(){return claims;}};
}
const confirmation={confirmed:true,validation_id:validation,payload_sha256:hash};
test("closed release or incomplete independent review never contacts provider",async()=>{
 for(const opts of [{release:false},{review:false}]){const m=setup(opts);assert.equal((await m.w.prepare(scope,draftId)).status,"blocked");assert.equal(m.calls.length,0);}
});
test("validation is separate from explicit confirmation; duplicate confirmation sends once",async()=>{
 const m=setup();const p=await m.w.prepare(scope,draftId);assert.equal(p.status,"confirmation_required");assert.equal(p.total_fils,129630);assert.equal(m.calls.length,1);assert.equal(m.calls[0].body,payload);
 assert.equal((await m.w.confirm(scope,{...confirmation,confirmed:false})).status,"blocked");
 assert.equal((await m.w.confirm(scope,{...confirmation,payload_sha256:"0".repeat(64)})).status,"blocked");
 const out=await Promise.all([m.w.confirm(scope,confirmation),m.w.confirm(scope,confirmation)]);
 assert.ok(out.some(x=>x.status==="accepted"));assert.equal(m.claims,1);assert.equal(m.calls.filter(x=>x.method==="POST"&&!x.url.endsWith("/validate")).length,1);
 assert.equal(m.calls[1].headers.Prefer,"respond-async");
});
test("timeout uses original receipt and independently matched document, never another send",async()=>{
 for(const mismatch of [false,true]){
  const m=setup({timeout:true,mismatch});await m.w.prepare(scope,draftId);
  assert.equal((await m.w.confirm(scope,confirmation)).status,"submission_unconfirmed");
  assert.equal((await m.w.confirm(scope,confirmation)).status,"submission_unconfirmed");
  assert.equal((await m.w.recover(scope,submission)).status,mismatch?"submission_unconfirmed":"accepted");
  assert.equal(m.claims,1);assert.equal(m.calls.filter(x=>x.method==="POST").length,2);
  assert.equal(m.calls[2].method,"GET");assert.equal(m.calls[2].headers["Idempotency-Key"],originalKey(invoice,hash));
 }
});
test("cross-company draft and confirmation do not contact provider",async()=>{
 const m=setup(),foreign={...scope,company:2};assert.equal((await m.w.prepare(foreign,draftId)).status,"blocked");assert.equal((await m.w.confirm(foreign,confirmation)).status,"blocked");assert.equal(m.calls.length,0);
});

test("M17 malformed or oversized successful HTTP receipt never triggers duplicate transmission",async()=>{
 for(const badReceipt of ['{"document_id":','x'.repeat(262145),new Uint8Array([0x22,0xff,0x22])]){
  const m=setup({badReceipt});assert.equal((await m.w.prepare(scope,draftId)).status,"confirmation_required");
  assert.equal((await m.w.confirm(scope,confirmation)).status,"submission_unconfirmed");
  assert.equal((await m.w.confirm(scope,confirmation)).status,"submission_unconfirmed");
  assert.equal(m.claims,1);
  assert.equal(m.calls.filter(x=>x.method==="POST"&&!x.url.endsWith("/validate")).length,1);
  assert.equal((await m.w.recover(scope,submission)).status,"accepted");
  assert.equal(m.calls.filter(x=>x.method==="POST"&&!x.url.endsWith("/validate")).length,1);
 }
});
