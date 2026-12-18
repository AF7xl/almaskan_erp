import test from "node:test";
import assert from "node:assert/strict";
import {buildSandboxCopy,createCustomerSandboxWorkflow} from "./customer_sandbox_workflow.mjs";

const id="12345678-1234-4123-8123-123456789abc";
const sourceId="22345678-1234-4123-8123-123456789abc";
const attempt="32345678-1234-4123-8123-123456789abc";
const source={id:sourceId,company_id:1,version:1,status:"issued",kind:"tax_invoice",billing_mode:"tax_percent",invoice_number:"PRIVATE-INV",subject:"Private project name",issued_at:"2026-12-15T10:00:00Z",installment_percent:30,taxable_base_fils:1000000,net_fils:300000,vat_fils:15000,total_fils:315000,lines:[{description:"Private job",charge_fils:300000,line_vat_fils:15000}],customer_snapshot:{name:"Real customer",trn:"100000000100003"}};
const grant={company_id:1,attempt_id:attempt,status:"authorized",grant_id:"tgr_test",taxpayer_id:"txpay_test",tin:"1000000001",approved_scopes:["invoices:read","invoices:write"]};
const matches=(r,f)=>Object.entries(f).every(([k,v])=>!v.startsWith("eq.")||String(r[k])===v.slice(3));
function harness(){
  let rows=[],calls=[],src=structuredClone(source),conn=structuredClone(grant),key="pk_test_demo",allowed=true,failSend=false,failValidation=false,clock=Date.parse("2026-12-18T00:00:00Z");
  const doc=()=>({document_id:"inv_test",invoice_number:"SBX-"+id,source_id:id,currency:"AED",total:"3150.00",delivery_status:"sent"});
  const run=createCustomerSandboxWorkflow({
    rest:async(table,f,method="GET",body)=>{
      assert.equal(table,"erp_wafeq_sandbox_documents");
      if(method==="POST"){if(rows.length)throw Error("duplicate");const r={...body,revision:0,created_at:new Date(clock).toISOString()};rows.push(r);return [structuredClone(r)];}
      const r=rows.filter(x=>matches(x,f));
      if(method==="PATCH")for(const i of r)Object.assign(i,body);
      return structuredClone(r);
    },loadSource:async(c,i)=>c===src.company_id&&i===src.id?src:null,allowed:async()=>allowed,
    getConnection:async c=>c===conn.company_id?conn:null,getKey:()=>key,parseTracking:()=>({reason:null,delivery_status:"sent",provider_document_status:"delivered"}),
    fetcher:async(url,opt)=>{
      assert.equal(opt.headers.Authorization,"Api-Key pk_test_demo");
      calls.push([url,opt.method,opt.body,opt.headers]);
      const payload=opt.body&&JSON.parse(opt.body);
      if(url.endsWith("/validate")&&failValidation)throw Error("validation timeout");
      if(url.endsWith("/validate"))return Response.json({invoice_id:payload.invoice_number,valid:true,errors:[],warnings:[],invoice_type_code:"380",route:"delivery",effective_recipient_id:payload.customer.id});
      if(opt.method==="POST"){if(failSend)throw Error("lost receipt");return Response.json({document_id:"inv_test",status:"queued"},{status:202});}
      if(url.endsWith("/receipt"))return Response.json({document_id:"inv_test",status:"queued"},{status:202});
      return Response.json(doc());
    },clock:()=>clock,newId:()=>id
  });
  return {rows,calls,src,conn,run:(a,d={},c=1)=>run("user",c,"sandbox_invoice_"+a,d),setKey:v=>key=v,setAllowed:v=>allowed=v,loseReceipt:()=>failSend=true,loseValidation:()=>failValidation=true,advance:ms=>clock+=ms};
}
const prepare={invoice_id:sourceId,confirmed:true},ref={sandbox_id:id},send={...ref,confirmed:true};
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
  assert.equal((await h.run("submit",send)).operation_status,"already_reserved_or_not_validated");
  assert.equal((await h.run("validate",ref)).operation_status,"validated");
  assert.equal((await h.run("submit",ref)).operation_status,"confirmation_required");
  const results=await Promise.all([h.run("submit",send),h.run("submit",send)]);
  assert.ok(results.some(x=>x.operation_status==="accepted"));
  assert.equal(h.calls.filter(x=>x[1]==="POST"&&x[0].endsWith("/invoices")).length,1);
  assert.equal((await h.run("track",ref)).operation_status,"tracked");
  const r=(await h.run("list")).documents[0];
  assert.equal(r.amount_status,"total_matched");assert.equal(r.delivery_status,"sent");
  assert.ok(!("payload" in r));assert.ok(!("grant_id" in r));
  assert.equal((await h.run("list",{},2)).documents.length,0);
  assert.equal((await h.run("track",ref,2)).operation_status,"permission_required");
});
test("live key, revoked permission, changed source and expired validation fail closed",async()=>{
  const h=harness();h.setKey("pk_live_wrong");assert.equal((await h.run("prepare",prepare)).operation_status,"setup_required");assert.equal(h.calls.length,0);
  h.setKey("pk_test_demo");h.setAllowed(false);assert.equal((await h.run("prepare",prepare)).operation_status,"access_denied");
  h.setAllowed(true);await h.run("prepare",prepare);await h.run("validate",ref);
  h.advance(16*60000);assert.equal((await h.run("submit",send)).operation_status,"validation_expired");
  await h.run("validate",ref);h.src.version=2;assert.equal((await h.run("submit",send)).operation_status,"source_changed");
  assert.equal(h.calls.filter(x=>x[0].endsWith("/invoices")).length,0);
});
test("uncertain send recovers original receipt without new POST",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);h.loseReceipt();
  assert.equal((await h.run("submit",send)).operation_status,"submission_unconfirmed");
  assert.equal((await h.run("submit",send)).operation_status,"already_reserved_or_not_validated");
  assert.equal((await h.run("recover",ref)).operation_status,"receipt_recovered");
  assert.equal(h.calls.filter(x=>x[1]==="POST"&&x[0].endsWith("/invoices")).length,1);
  assert.equal(h.calls.find(x=>x[0].endsWith("/receipt"))[3]["Idempotency-Key"],"SBX-"+id);
});

test("uncertain revalidation invalidates previous successful evidence",async()=>{
  const h=harness();await h.run("prepare",prepare);await h.run("validate",ref);
  h.loseValidation();
  assert.equal((await h.run("validate",ref)).operation_status,"validation_unavailable");
  assert.equal((await h.run("submit",send)).operation_status,"already_reserved_or_not_validated");
  assert.equal(h.calls.filter(x=>x[0].endsWith("/invoices")).length,0);
});
