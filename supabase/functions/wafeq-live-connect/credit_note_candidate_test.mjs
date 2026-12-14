import test from "node:test";
import assert from "node:assert/strict";
import {webcrypto} from "node:crypto";
import {bodyHash} from "./live_submission_machine.mjs";
import {buildCreditCandidate,createCreditValidation} from "./credit_note_candidate.mjs";
import {createCreditWorkflow} from "./credit_workflow.mjs";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const id=n=>"11111111-1111-4111-8111-"+String(n).padStart(12,"0"),recipient="0235:1990000002";
const payload=JSON.stringify({invoice_number:"CI-001",source_id:id(1),issue_date:"2026-12-01",due_date:"2026-12-31",currency:"AED",customer:{id:recipient,name:"Synthetic buyer",vat_number:"199000000200003"},line_items:[{description:"Service",quantity:1,unit_code:"E48",unit_price:10000,tax_category:"S",tax_percent:5}]});
const original={id:id(2),invoice_id:id(1),company_id:1,connection_attempt_id:id(3),taxpayer_id:"txpay_ci",grant_id:"tgr_ci",status:"accepted",document_id:"inv_ci",evidence_sha256:"a".repeat(64),payload,payload_sha256:await bodyHash(payload),net_fils:1000000,vat_fils:50000,total_fils:1050000};
const plan={id:id(4),status:"planned_locally",company_id:1,original_submission_id:original.id,original_invoice_id:original.invoice_id,original_document_id:original.document_id,original_evidence_sha256:original.evidence_sha256,original_invoice_number:"CI-001",original_issue_date:"2026-12-01",reason:"Agreed price reduction",original_net_fils:1000000,original_vat_fils:50000,previous_credit_net_fils:0,previous_credit_vat_fils:0,net_fils:200000,vat_fils:10000,total_fils:210000};
const review={independent_review:true,original_delivery_status:"delivered_confirmed",original_reporting_status:"reported",number_reserved:true,credit_note_number:"CN-CI-001",issue_date:"2026-12-14",reason_code:"DL8.61.1.C"};
test("linked 381 candidate uses original buyer and positive credit values without due date",async()=>{
 const c=await buildCreditCandidate(plan,original,review),p=JSON.parse(c.payload);
 assert.equal(c.status,"candidate_prepared");assert.equal(c.send_enabled,false);
 assert.equal(p.previous_document_id,"inv_ci");assert.equal(p.previous_invoice_source,"ap");assert.equal(p.credit_note_number,"CN-CI-001");assert.equal(p.source_id,plan.id);
 assert.equal(p.line_items[0].unit_price,2000);assert.equal(p.customer.id,recipient);assert.equal(p.due_date,undefined);assert.equal(p.invoice_number,undefined);assert.equal(p.previous_invoice_number,undefined);
 assert.equal(await bodyHash(c.payload),c.payload_sha256);
});
test("mismatched originals, unreviewed credits, unsupported reasons and excess credits block",async()=>{
 for(const x of [{company_id:2},{original_document_id:"inv_other"},{status:"abandoned"},{net_fils:1000001},{vat_fils:9999}])assert.equal((await buildCreditCandidate({...plan,...x},original,review)).status,"blocked");
 for(const x of [{independent_review:false},{reason_code:"DL8.61.1.E"},{reason_code:"VD"},{credit_note_number:"CI-001"},{issue_date:"2026-11-30"},{original_reporting_status:"withdrawn"}])assert.equal((await buildCreditCandidate(plan,original,{...review,...x})).status,"blocked");
 const small={...plan,net_fils:10,vat_fils:0,total_fils:10,previous_credit_net_fils:10,previous_credit_vat_fils:1};
 assert.equal((await buildCreditCandidate(small,original,review)).reason,"individual_vat_rounding_review");
});
test("validation uses only non-transmitting endpoint, exact grant and exact payload",async()=>{
 const candidate=await buildCreditCandidate(plan,original,review),calls=[];
 const grant={active:true,environment:"live",company_id:1,connection_attempt_id:original.connection_attempt_id,taxpayer_id:original.taxpayer_id,grant_id:original.grant_id,scopes:["invoices:read","invoices:write","taxpayer:read"]};
 const reply={valid:true,invoice_id:review.credit_note_number,invoice_type_code:"381",profile_execution_id:"00000000",effective_recipient_id:recipient,route:"delivery",errors:[],warnings:[]};
 const deps={key:"pk_live_fixture",releaseGate:async()=>true,resolveGrant:async()=>grant,fetcher:async(url,opts)=>{calls.push({url,opts});return new Response(JSON.stringify(reply),{status:200});}};
 assert.equal((await createCreditValidation({...deps,releaseGate:async()=>false})(candidate,plan,original,review)).status,"blocked");
 assert.equal((await createCreditValidation(deps)({...candidate,payload:"{}"},plan,original,review)).status,"blocked");
 assert.equal(calls.length,0);
 assert.equal((await createCreditValidation(deps)(candidate,plan,original,review)).status,"validated_candidate");
 assert.equal(calls.length,1);assert.equal(calls[0].url,"https://api.wafeq.com/ae/v1/credit-notes/validate");assert.equal(calls[0].opts.body,candidate.payload);assert.equal(calls[0].opts.headers["x-ae-grant-id"],grant.grant_id);
 assert.equal((await createCreditValidation({...deps,fetcher:async()=>new Response(JSON.stringify({...reply,invoice_type_code:"380"}))})(candidate,plan,original,review)).status,"blocked");
});

test("credit workflow sends one exact approved payload, then recovery only",async()=>{
 const candidate=await buildCreditCandidate(plan,original,review),scope={company:1,user:id(8)},calls=[];
 const grant={active:true,environment:"live",company_id:1,connection_attempt_id:original.connection_attempt_id,taxpayer_id:original.taxpayer_id,grant_id:original.grant_id,scopes:["invoices:read","invoices:write","taxpayer:read"]};
 const reply={valid:true,invoice_id:review.credit_note_number,invoice_type_code:"381",profile_execution_id:"00000000",effective_recipient_id:recipient,route:"delivery",errors:[],warnings:[]};
 let status="number_reserved",release=true,claimCount=0;
 const q=()=>({...candidate,status,company_id:1});
 const rpc=async(name,p)=>{
  if(name==="erp_live_credit_issue_enabled"||name==="erp_live_submission_release_enabled")return release;
  if(name==="erp_credit_reserve_number")return q();
  if(name==="erp_credit_load_candidate")return {plan:{...plan,prepared_by:scope.user},original,review,issuance:q()};
  if(name==="erp_credit_store_validation"){assert.equal(p.p_payload,candidate.payload);assert.equal(p.p_response.invoice_type_code,"381");status="validated";return q();}
  if(name==="erp_credit_claim"){if(status!=="validated")return null;claimCount++;status="submitting";return q();}
  if(name==="erp_credit_mark_uncertain"){status="uncertain";return true;}
  throw Error(name);
 };
 const flow=createCreditWorkflow({rpc,key:"pk_live_fixture",resolveGrant:async()=>grant,verifyFresh:async()=>true,fetcher:async(url,opts)=>{calls.push({url,opts});if(url.endsWith("/validate"))return new Response(JSON.stringify(reply));throw Error("fictional send timeout");}});
 release=false;assert.equal((await flow.prepare(scope,plan.id)).status,"blocked");assert.equal(calls.length,0);release=true;
 const prepared=await flow.prepare(scope,plan.id);assert.equal(prepared.status,"confirmation_required");assert.equal(calls.length,1);
 assert.equal((await flow.confirm(scope,{confirmed:true,draft_id:plan.id,payload_sha256:"0".repeat(64)})).status,"blocked");
 assert.equal((await flow.confirm(scope,{confirmed:true,draft_id:plan.id,payload_sha256:candidate.payload_sha256})).status,"submission_unconfirmed");
 assert.equal(claimCount,1);assert.equal(status,"uncertain");assert.equal(calls.length,2);assert.ok(calls[1].url.endsWith("/credit-notes"));assert.equal(calls[1].opts.body,candidate.payload);assert.equal(calls[1].opts.headers["Idempotency-Key"],candidate.idempotency_key);assert.equal(calls[1].opts.headers.Prefer,"respond-async");
 await flow.confirm(scope,{confirmed:true,draft_id:plan.id,payload_sha256:candidate.payload_sha256});assert.equal(calls.length,2);assert.equal(claimCount,1);
});
