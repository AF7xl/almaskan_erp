import {parseTracking} from "./tracking.ts";
import test from "node:test";
import assert from "node:assert/strict";
import {buildSandboxCopy,createWafeqSandboxProvider} from "./wafeq_sandbox_provider.mjs";
import {createCustomerSandboxWorkflow} from "./customer_sandbox_workflow.mjs";

const id="12345678-1234-4123-8123-123456789abc";
const sourceId="22345678-1234-4123-8123-123456789abc";
const attempt="32345678-1234-4123-8123-123456789abc";
const source={id:sourceId,company_id:1,version:1,status:"issued",kind:"tax_invoice",billing_mode:"tax_percent",invoice_number:"PRIVATE-INV",subject:"Private project name",issued_at:"2026-12-15T10:00:00Z",installment_percent:30,taxable_base_fils:1000000,net_fils:300000,vat_fils:15000,total_fils:315000,lines:[{description:"Private job",charge_fils:300000,line_vat_fils:15000}],customer_snapshot:{name:"Real customer",trn:"100000000100003"}};
const grant={company_id:1,attempt_id:attempt,status:"authorized",grant_id:"tgr_test",taxpayer_id:"txpay_test",tin:"1000000001",approved_scopes:["invoices:read","invoices:write"]};
const matches=(r,f)=>Object.entries(f).every(([k,v])=>!v.startsWith("eq.")||String(r[k])===v.slice(3));
function harness(){
  let lookup=null,delivery="forwarded",tax="not_reported";
  let rows=[],calls=[],sourceReads=0,src=structuredClone(source),conn=structuredClone(grant),key="pk_test_demo",allowed=true,failSend=false,failValidation=false,profile="00000000",scenario="delivery",xmlMismatch=false,xmlHash="a",wrongIdentity=false,nextId=id,outsideCredit=false,clock=Date.parse("2026-12-18T00:00:00Z");
  const doc=docId=>({document_id:docId,invoice_number:"SBX-"+(docId==="inv_credit"?nextId:id),source_id:wrongIdentity?sourceId:docId==="inv_credit"?nextId:id,currency:"AED",total:rows[0]?.source_kind==="practice"?"1050.00":"3150.00",delivery_status:scenario==="reporting_only"?"not_applicable":delivery,tdd_status:tax,invoice_type_code:docId==="inv_credit"?"381":"380",...(outsideCredit&&docId==="inv_test"?{credited_by_invoice_number:"OTHER"}:{})});
  const run=(...args)=>createCustomerSandboxWorkflow({
    rest:async(table,f,method="GET",body)=>{
      assert.equal(table,"erp_wafeq_sandbox_documents");
      if(method==="POST"){if(rows.some(r=>r.id===body.id||r.parent_sandbox_id&&r.parent_sandbox_id===body.parent_sandbox_id||r.source_invoice_id===body.source_invoice_id&&r.source_version===body.source_version&&r.scenario===body.scenario&&r.document_kind===body.document_kind))throw Error("duplicate");const r={...body,revision:0,created_at:new Date(clock).toISOString()};rows.push(r);return [structuredClone(r)];}
      const r=rows.filter(x=>matches(x,f));
      if(method==="PATCH")for(const i of r)Object.assign(i,body);
      return structuredClone(r);
    },loadSource:async(c,i)=>{sourceReads++;return c===src.company_id&&i===src.id?src:null;},allowed:async()=>allowed,
    getConnection:async c=>c===conn.company_id?conn:null,provider:createWafeqSandboxProvider({getKey:()=>key,parseTracking,
    verifyXml:async()=>({sha256:xmlHash.repeat(64),evidence:{status:"matched",net_fils:300000,vat_fils:xmlMismatch?15001:15000,total_fils:315000,reference_count:0,checks:Object.fromEntries(["identity","currency","amounts","vat_category","line_amount","line_quantity","line_price","line_base_quantity","line_vat_category","line_vat_rate","seller","buyer","references","no_extra_charges"].map(k=>[k,true]))}}),
    fetcher:async(url,opt)=>{
      assert.equal(opt.headers.Authorization,"Api-Key pk_test_demo");
      calls.push([url,opt.method,opt.body,opt.headers]);
      const payload=opt.body&&JSON.parse(opt.body);
      if(url.endsWith("/validate")&&failValidation)throw Error("validation timeout");
      if(url.endsWith("/validate"))return Response.json({invoice_id:payload.invoice_number??payload.credit_note_number,valid:true,errors:[],warnings:scenario==="directory_unavailable"?[{code:"smp_unavailable"}]:[],invoice_type_code:payload.credit_note_number?"381":"380",profile_execution_id:profile,route:scenario==="directory_unavailable"?"unconfirmed":scenario,effective_recipient_id:scenario==="reporting_only"?"0235:9900000098":payload.customer.id});
      if(opt.method==="POST"){if(failSend)throw Error("lost receipt");return Response.json({document_id:url.endsWith("/credit-notes")?"inv_credit":"inv_test",status:scenario==="reporting_only"?"reporting_only":"queued"},{status:202});}
      if(url.endsWith("/receipt"))return Response.json({document_id:"inv_test",status:"queued"},{status:202});
      if(lookup)return lookup(url,doc("inv_test"));
      return Response.json(doc(url.split("/").at(-1)));
    }}),clock:()=>clock,newId:()=>nextId
  })(...args);
  return {rows,calls,src,conn,sourceReads:()=>sourceReads,practice:d=>run("user",1,"sandbox_practice_prepare",d),run:(a,d={},c=1)=>run("user",c,"sandbox_invoice_"+a,d),setKey:v=>key=v,setAllowed:v=>allowed=v,loseReceipt:()=>failSend=true,loseValidation:()=>failValidation=true,setScenario:v=>scenario=v,setProfile:v=>profile=v,setXmlMismatch:()=>xmlMismatch=true,changeXml:()=>xmlHash="b",badIdentity:()=>wrongIdentity=true,setTax:v=>tax=v,setDelivery:v=>delivery=v,setLookup:v=>lookup=v,setId:v=>nextId=v,setOutsideCredit:()=>outsideCredit=true,credit:(d)=>run("user",1,"sandbox_credit_prepare",d),advance:ms=>clock+=ms};
}
const prepare={invoice_id:sourceId,confirmed:true},ref={sandbox_id:id},send=h=>({...ref,confirmed:true,validation_revision:h.rows[0]?.revision});
test("copy preserves exact amount and uses fictional buyer and provider reference",()=>{
  const r=buildSandboxCopy(source,grant,id),p=JSON.parse(r.payload);
  assert.equal(r.total_fils,315000);assert.equal(p.line_items[0].unit_price,3000);assert.equal(p.customer.name,"InfitBooks Sandbox Buyer");
  assert.equal(p.invoice_number,"SBX-"+id);assert.equal(p.source_id,id);
  for(const value of ["PRIVATE-INV","Private project name","Private job","Real customer","100000000100003",sourceId])assert.ok(!r.payload.includes(value));
  assert.equal(buildSandboxCopy({...source,company_id:2},grant,id),null);
  assert.equal(buildSandboxCopy({...source,total_fils:315001},grant,id),null);
  assert.equal(buildSandboxCopy({...source,_einvoice_credited:true},grant,id),null);
});
test("prepare, validate, submit, track; no double send and no cross-company evidence",async()=>{
  const h=harness();
  assert.equal((await h.run("prepare",prepare)).operation_status,"prepared");
  assert.equal((await h.run("prepare",prepare)).operation_status,"already_prepared");
  assert.equal(h.calls.length,0);
  assert.equal((await h.run("submit",send(h))).operation_status,"already_reserved_or_not_validated");
  assert.equal((await h.run("validate",ref)).operation_status,"validated");
  assert.equal((await h.run("submit",ref)).operation_status,"confirmation_required");
  const results=await Promise.all([h.run("submit",send(h)),h.run("submit",send(h))]);
  assert.ok(results.some(x=>x.operation_status==="accepted"));
  assert.equal(h.calls.filter(x=>x[1]==="POST"&&x[0].endsWith("/invoices")).length,1);
  assert.equal((await h.run("track",ref)).operation_status,"tracked");
  const r=(await h.run("list")).documents[0];
  assert.equal(r.amount_status,"total_matched");assert.equal(r.delivery_status,"forwarded");assert.equal(r.tracking_state,"verified");
  assert.equal((await h.run("verify_xml",ref)).operation_status,"xml_matched");
  assert.ok(!("payload" in r));assert.ok(!("grant_id" in r));
  assert.equal((await h.run("list",{},2)).documents.length,0);
  assert.equal((await h.run("track",ref,2)).operation_status,"permission_required");
});
test("live key, revoked permission, changed source and expired validation fail closed",async()=>{
  const h=harness();h.setKey("pk_live_wrong");assert.equal((await h.run("prepare",prepare)).operation_status,"setup_required");assert.equal(h.calls.length,0);
  h.setKey("pk_test_demo");h.setAllowed(false);assert.equal((await h.run("prepare",prepare)).operation_status,"access_denied");
  h.setAllowed(true);await h.run("prepare",prepare);await h.run("validate",ref);
  assert.equal((await h.run("list")).documents[0].validation_current,true);
  h.advance(16*60000);
  assert.equal((await h.run("list")).documents[0].validation_current,false);
  assert.equal((await h.run("submit",send(h))).operation_status,"validation_expired");
  await h.run("validate",ref);h.src.version=2;assert.equal((await h.run("submit",send(h))).operation_status,"source_changed");
  assert.equal(h.calls.filter(x=>x[0].endsWith("/invoices")).length,0);
});
test("uncertain send recovers original receipt without new POST",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);h.loseReceipt();
  assert.equal((await h.run("submit",send(h))).operation_status,"submission_unconfirmed");
  assert.equal((await h.run("submit",send(h))).operation_status,"already_reserved_or_not_validated");
  assert.equal((await h.run("recover",ref)).operation_status,"receipt_recovered");
  assert.equal(h.calls.filter(x=>x[1]==="POST"&&x[0].endsWith("/invoices")).length,1);
  assert.equal(h.calls.find(x=>x[0].endsWith("/receipt"))[3]["Idempotency-Key"],"SBX-"+id);
});

test("uncertain revalidation invalidates previous successful evidence",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);
  h.loseValidation();
  assert.equal((await h.run("validate",ref)).operation_status,"validation_unavailable");
  assert.equal((await h.run("submit",send(h))).operation_status,"already_reserved_or_not_validated");
  assert.equal(h.calls.filter(x=>x[0].endsWith("/invoices")).length,0);
});

test("explicit confirmation is bound to the reviewed validation revision and ordinary profile",async()=>{
  const h=harness();await h.run("prepare",prepare);h.setProfile("00001000");
  assert.equal((await h.run("validate",ref)).operation_status,"validation_rejected");
  assert.equal((await h.run("submit",send(h))).operation_status,"already_reserved_or_not_validated");
  h.setProfile("00000000");await h.run("validate",ref);
  const older=send(h);await h.run("validate",ref);
  assert.equal((await h.run("submit",older)).operation_status,"validation_changed");
  assert.equal(h.calls.filter(x=>x[1]==="POST"&&x[0].endsWith("/invoices")).length,0);
});
test("reporting-only route uses the official test buyer and never claims reporting occurred",async()=>{
  const h=harness();h.setScenario("reporting_only");
  await h.run("prepare",{...prepare,scenario:"reporting_only"});
  assert.equal(JSON.parse(h.rows[0].payload).customer.id,"0235:1999201000");
  assert.equal((await h.run("validate",ref)).operation_status,"validated");
  assert.equal((await h.run("submit",send(h))).operation_status,"accepted");
  assert.equal((await h.run("track",ref)).operation_status,"tracked");
  assert.equal(h.rows[0].tax_observation,"not_reported");
  assert.equal((await h.run("verify_xml",ref)).operation_status,"xml_route_not_supported");
});
test("directory unavailable practice must never send even if validation claims valid",async()=>{
  const h=harness();h.setScenario("directory_unavailable");
  await h.run("prepare",{...prepare,scenario:"directory_unavailable"});
  assert.equal(JSON.parse(h.rows[0].payload).customer.id,"0235:1999202000");
  assert.equal((await h.run("validate",ref)).operation_status,"expected_directory_block");
  assert.equal((await h.run("submit",send(h))).operation_status,"already_reserved_or_not_validated");
  assert.equal(h.calls.filter(x=>x[1]==="POST"&&x[0].endsWith("/invoices")).length,0);
});
test("XML with mismatched VAT is never marked matched even with provider success flags",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);await h.run("submit",send(h));await h.run("track",ref);
  h.setXmlMismatch();
  assert.equal((await h.run("verify_xml",ref)).operation_status,"xml_mismatch");
  assert.equal(h.rows[0].xml_status,"mismatch");
});

test("only one full linked sandbox credit may be validated and submitted, with an independent key",async()=>{
  const h=harness(),creditId="42345678-1234-4123-8123-123456789abc",creditRef={sandbox_id:creditId};
  await h.run("prepare",prepare);await h.run("validate",ref);await h.run("submit",send(h));
  h.setId(creditId);
  assert.equal((await h.credit({...ref,confirmed:true})).operation_status,"credit_original_required");
  await h.run("track",ref);await h.run("verify_xml",ref);
  assert.equal((await h.credit({...ref,confirmed:true})).operation_status,"credit_prepared");
  assert.equal((await h.credit({...ref,confirmed:true})).operation_status,"already_prepared");
  const c=h.rows[1],p=JSON.parse(c.payload);
  assert.equal(c.document_kind,"credit_note");assert.equal(c.parent_sandbox_id,id);
  assert.equal(p.previous_document_id,"inv_test");assert.equal(p.previous_invoice_source,"ap");
  assert.equal(p.credit_note_reason_code,"DL8.61.1.A");
  assert.equal(p.credit_note_number,"SBX-"+creditId);assert.ok(!("due_date" in p));assert.equal(c.total_fils,315000);
  assert.equal((await h.run("validate",creditRef)).operation_status,"validated");
  const confirm={...creditRef,confirmed:true,validation_revision:h.rows[1].revision};
  await Promise.all([h.run("submit",confirm),h.run("submit",confirm)]);
  assert.equal(h.calls.filter(x=>x[0].endsWith("/credit-notes")&&x[1]==="POST").length,1);
  assert.equal(h.calls.find(x=>x[0].endsWith("/credit-notes")&&x[1]==="POST")[3]["Idempotency-Key"],"SBX-"+creditId);
  assert.equal((await h.run("track",creditRef)).operation_status,"tracked");
  assert.equal((await h.run("verify_xml",creditRef)).operation_status,"xml_route_not_supported");
  assert.equal(h.rows[0].status,"accepted");
});
test("credit is blocked if the provider reports an existing credit outside InfitBooks",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);await h.run("submit",send(h));await h.run("track",ref);await h.run("verify_xml",ref);
  h.setId("52345678-1234-4123-8123-123456789abc");h.setOutsideCredit();
  assert.equal((await h.credit({...ref,confirmed:true})).operation_status,"credit_original_required");
  assert.equal(h.rows.length,1);
});

test("provider identity mismatch invalidates the current status check",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);await h.run("submit",send(h));await h.run("track",ref);
  h.badIdentity();
  assert.equal((await h.run("track",ref)).operation_status,"tracking_unavailable");assert.equal(h.rows[0].tracking_state,"unavailable");
  assert.equal((await h.run("verify_xml",ref)).operation_status,"tracking_required");
});
test("changed XML and unexpected sandbox tax observation require review",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);await h.run("submit",send(h));await h.run("track",ref);await h.run("verify_xml",ref);
  h.changeXml();
  assert.equal((await h.run("verify_xml",ref)).operation_status,"xml_changed");assert.equal(h.rows[0].xml_status,"mismatch");assert.equal(h.rows[0].xml_sha256,"a".repeat(64));
  h.setTax("unknown");
  assert.equal((await h.run("track",ref)).operation_status,"tracking_needs_review");assert.equal(h.rows[0].tax_observation,"unexpected");
});

test("a first-time customer can practise without reading or creating an accounting invoice",async()=>{
  const h=harness();
  assert.equal((await h.practice({confirmed:false})).operation_status,"confirmation_required");
  assert.equal((await h.practice({confirmed:true})).operation_status,"prepared");
  assert.equal((await h.practice({confirmed:true})).operation_status,"already_prepared");
  assert.equal(h.rows[0].source_kind,"practice");
  assert.equal(h.rows[0].source_invoice_id,id);assert.equal(h.rows[0].total_fils,105000);
  assert.equal(h.sourceReads(),0);assert.equal(h.calls.length,0);
  assert.equal((await h.run("validate",ref)).operation_status,"validated");
  assert.equal((await h.run("submit",send(h))).operation_status,"accepted");
  assert.equal((await h.run("track",ref)).operation_status,"tracked");
  assert.equal(h.sourceReads(),0);
});

async function submitted(){
  const h=harness();
  await h.run("prepare",prepare);await h.run("validate",ref);
  assert.equal((await h.run("submit",send(h))).operation_status,"accepted");
  return h;
}
test("Wafeq simulated reporting, sent and final delivery are distinct from live filing",async()=>{
  const h=await submitted();
  h.setDelivery("sent");h.setTax("reporting");
  const pending=await h.run("track",ref);
  assert.equal(pending.document.tracking_reason,"report_pending");
  assert.equal(pending.document.delivery_status,"sent");
  assert.equal(pending.document.amount_status,"total_matched");
  h.setTax("reported");
  const result=await h.run("track",ref);
  assert.equal(result.operation_status,"tracked");
  assert.equal(result.document.tax_observation,"simulated_reported");
  assert.equal(result.document.tracking_reason,null);
  assert.equal(result.send_enabled,false);
  await h.run("verify_xml",ref);
  h.setId("42345678-1234-4123-8123-123456789abc");
  assert.equal((await h.credit({...ref,confirmed:true})).operation_status,"credit_original_required");
  h.setDelivery("delivered_confirmed");
  await h.run("track",ref);
  assert.equal((await h.credit({...ref,confirmed:true})).operation_status,"credit_prepared");
});
test("incomplete detail or 404 falls back to one exact scoped outbound match, GET only",async()=>{
  for(const missing of [true,false]){
    const h=await submitted();
    h.setLookup((url,d)=>{
      if(!url.includes("?"))return missing?new Response(null,{status:404}):Response.json({...d,source_id:null});
      const hit={...d,document_id:undefined,id:d.document_id,total:undefined,total_exact:"3150.0000",invoice_type_code:380,tdd_status:"reported"};
      return Response.json({data:{items:[{...d,document_id:"inv_other"},hit]}});
    });
    const result=await h.run("track",ref);
    assert.equal(result.operation_status,"tracked");
    assert.equal(result.document.observed_total_fils,315000);
    assert.deepEqual(h.calls.slice(-2).map(([url,method,,headers])=>[url.split("/v1/")[1],method,headers["x-ae-grant-id"]]),
      [["invoices/inv_test","GET","tgr_test"],["invoices?direction=outbound&limit=50&offset=0","GET","tgr_test"]]);
    assert.equal(h.calls.filter(x=>x[1]==="POST"&&x[0].endsWith("/invoices")).length,1);
  }
});
test("ambiguous or incomplete list data never verifies the saved submission",async()=>{
  for(const [reason,items] of [["duplicate_match",d=>[d,d]],["missing_identity",d=>[{...d,source_id:null}]],["not_found",()=>[]]]){
    const h=await submitted();
    h.setLookup((url,d)=>url.includes("?")?Response.json({items:items(d)}):new Response(null,{status:404}));
    const r=await h.run("track",ref);
    assert.equal(r.document.tracking_reason,reason);assert.equal(r.document.status,"accepted");
    assert.equal((await h.run("verify_xml",ref)).operation_status,"tracking_required");
  }
});
test("conflicts, provider errors and outages are specific, sanitized, and never retried via list",async()=>{
  const h=await submitted();
  for(const [reason,get] of [
    ["permission",()=>new Response("secret",{status:403})],
    ["rate_limit",()=>new Response("secret",{status:429})],
    ["provider_error",()=>new Response("secret",{status:503})],
    ["network",()=>{throw Error("secret");}],
    ["invalid_response",()=>new Response("secret")],
    ["identity_conflict",d=>Response.json({...d,id:"inv_other"})],
    ["identity_conflict",d=>Response.json({...d,taxpayer_id:"txpay_wrong"})],
    ["identity_conflict",d=>Response.json({...d,direction:"inbound"})],
    ["currency_conflict",d=>Response.json({...d,currency:"USD"})],
    ["amount_conflict",d=>Response.json({...d,total_exact:"3150.001"})],
    ["amount_conflict",d=>Response.json({...d,total_exact:"3150.01"})],
    ["amount_mismatch",d=>Response.json({...d,total:"3150.01"})],
    ["report_problem",d=>Response.json({...d,tdd_status:"withdrawn"})],
  ]){
    h.setLookup((url,d)=>get(d));
    const before=h.calls.length,result=await h.run("track",ref);
    assert.equal(result.document.tracking_reason,reason);
    assert.equal(result.document.document_id,"inv_test");
    assert.equal(h.calls.length,before+1);
    assert.equal(h.calls.at(-1)[1],"GET");
    assert.doesNotMatch(JSON.stringify(result),/secret/);
    assert.equal((await h.run("verify_xml",ref)).operation_status,"tracking_required");
  }
});

test("replacement adapter uses a separate store and the same confirmation and tracking rules",async()=>{
  const events=[], records=[];
  let override={};
  const adapter={
    environment:"sandbox",id:"demo",table:"erp_demo_sandbox_documents",configured:true,
    authorized:r=>r.grant_id==="demo-grant",
    validReference:id=>id==="demo-ref",
    sandboxRoute:()=>({route:"delivery"}),
    buildSandboxCopy:(s,row,id)=>({id,company_id:1,invoice_number:"Sample",source_invoice_id:s.id,
      source_version:1,document_kind:"invoice",scenario:"delivery",source_kind:"erp_invoice",
      connection_attempt_id:row.attempt_id,taxpayer_id:row.taxpayer_id,grant_id:row.grant_id,total_fils:315000}),
    bind:()=>({
      validate:async()=>({valid:true,outcome:"validated",errors:[],warnings:[],observedRoute:"delivery"}),
      submit:async()=>{events.push("send");return {status:"queued",document_id:"demo-ref"};},
      track:async()=>{events.push("lookup");return {tracking:{reason:null,delivery_status:"forwarded"},amounts:{status:"total_matched",observed_total_fils:315000},tax:"simulated_reported",...override};},
    })
  };
  const workflow=createCustomerSandboxWorkflow({provider:adapter,allowed:async()=>true,
    getConnection:async()=>({...grant,grant_id:"demo-grant",taxpayer_id:"demo-company"}),
    newId:()=>id,loadSource:async()=>source,
    rest:async(table,filters,method,body)=>{
      assert.equal(table,adapter.table);
      if(method==="POST"){records.push({...body,revision:0});return structuredClone(records);}
      const found=records.filter(x=>matches(x,filters));
      if(method==="PATCH")for(const row of found)Object.assign(row,body);
      return structuredClone(found);
    }
  });
  const run=(action,data)=>workflow("admin",1,"sandbox_invoice_"+action,data);
  assert.equal((await run("prepare",prepare)).operation_status,"prepared");
  assert.equal((await run("validate",ref)).operation_status,"validated");
  assert.equal((await run("submit",ref)).operation_status,"confirmation_required");
  const confirmed={...ref,confirmed:true,validation_revision:records[0].revision};
  assert.equal((await run("submit",confirmed)).operation_status,"accepted");
  await run("submit",confirmed);
  assert.equal((await run("track",ref)).document.delivery_status,"forwarded");
  assert.deepEqual(events,["send","lookup"]);
  for(const [reason,change] of [
    ["amount_conflict",{amounts:{status:"total_matched",observed_total_fils:315001}}],
    ["invalid_response",{tax:undefined}],
    ["missing_delivery",{tracking:{reason:null,delivery_status:"unknown"}}],
  ]){
    override=change;
    const result=await run("track",ref);
    assert.equal(result.document.tracking_state,"unavailable");
    assert.equal(result.document.tracking_reason,reason);
    assert.equal(result.document.status,"accepted");
  }
  assert.equal(events.filter(e=>e==="send").length,1);
  assert.throws(()=>createCustomerSandboxWorkflow({provider:{...adapter,environment:"live"}}));
  assert.throws(()=>createCustomerSandboxWorkflow({provider:{...adapter,table:"erp_wafeq_sandbox_documents"}}));
  assert.equal((await run("list",{provider_id:"wafeq"})).operation_status,"invalid_request");
});
