import test from "node:test";
import assert from "node:assert/strict";
import {guideErpInvoice} from "./erp_invoice_preview.mjs";
const id=n=>String(n).padStart(8,"0")+"-1111-4111-8111-111111111111";
const buyer={id:id(99),name:"Synthetic buyer",address:"Test address",trn:"199000000200003",customer_type:"company"};
const seller={legal_name:"Synthetic seller",address:"Test seller address",trn:"199000000100003"};
const p={street:"Test street",city:"Dubai",emirate:"DXB",tin:"1990000002"};
const invoice=(n,pct,prior=0)=>({id:id(n),company_id:1,project_id:id(98),quote_id:null,family_id:id(n),status:"issued",kind:"tax_invoice",billing_mode:"tax_percent",invoice_number:"TEST-"+n,subject:"Gypsum works",issued_at:"2026-12-"+String(n+10).padStart(2,"0")+"T06:00:00Z",supply_date:"2026-12-10",installment_percent:pct,taxable_base_fils:1000000,prior_net_fils:prior,net_fils:pct*10000,vat_fils:pct*500,total_fils:pct*10500,company_snapshot:seller,customer_snapshot:buyer,lines:[{description:"Gypsum works",charge_fils:pct*10000,line_vat_fils:pct*500}]});
const a=invoice(1,30),b=invoice(2,40),c=invoice(3,30);
const ctx={manualCandidates:[a,b,c],manualCandidatesComplete:true,currentBuyer:buyer,buyerProfile:p,sellerProfile:{...p,tin:"1990000001"}};
const options={due_date:"2027-01-15",scope_confirmed:true,history_confirmed:true,details_confirmed:true,stage:"final",prior_ids:[a.id,b.id]};
test("manual draft uses selected saved history and exact shared financial values, never sends",()=>{
  const d=guideErpInvoice(c,ctx,options);
  assert.equal(d.draft_status,"draft_prepared",JSON.stringify(d));
  assert.equal(d.send_enabled,false);
  assert.equal(d.draft.line_items[0].unit_price,3000);
  assert.equal(d.draft.customer.id,"0235:1990000002");
  assert.deepEqual(d.draft.preceding_invoices.map(x=>x.invoice_number),["TEST-1","TEST-2"]);
  assert.equal(d.draft_remaining_fils,0);
  assert.ok(d.draft_requirements.includes("production_identity_review"));
  assert.ok(d.draft_requirements.includes("contract_history_review"));
});
test("block missing identity, invalid date, history, foreign/cancelled invoice and scope confirmation",()=>{
  for(const o of [{due_date:"2026-02-30"},{prior_ids:[a.id]},{prior_ids:[a.id,a.id]},{prior_ids:[id(999)]},{scope_confirmed:false},{stage:"advance"},{history_confirmed:false},{details_confirmed:false}])assert.equal(guideErpInvoice(c,ctx,{...options,...o}).draft_status,"blocked");
  for(const x of [{manualCandidatesComplete:false},{buyerProfile:null},{currentBuyer:{...buyer,address:"Changed"}},{manualCandidates:[{...a,company_id:2},b,c]},{manualCandidates:[{...a,_einvoice_credited:true},b,c]}])assert.equal(guideErpInvoice(c,{...ctx,...x},options).draft_status,"blocked");
  assert.equal(guideErpInvoice({...c,_einvoice_removed:true},ctx,options).status,"blocked");
});
test("linked history cannot be overridden; preview does not infer transmission",()=>{
  const linked=[a,b,c].map((r,i)=>({...r,quote_id:id(95),family_id:id(96),prior_net_fils:[0,300000,700000][i]}));
  const context={...ctx,history:linked,historyComplete:true};
  assert.equal(guideErpInvoice(linked[2],context,options).draft_status,"blocked");
  const d=guideErpInvoice(linked[2],context,{...options,prior_ids:[]});
  assert.equal(d.draft_status,"draft_prepared",JSON.stringify(d));
  assert.ok(d.draft_requirements.includes("prior_einvoice_confirmation"));
});

test("first partial linked or manual invoice can be progress without inventing earlier billing",()=>{
  const linked={...a,quote_id:id(95),family_id:id(96)};
  const context={...ctx,history:[linked],historyComplete:true};
  const selected={...options,stage:"progress",prior_ids:[]};
  const d=guideErpInvoice(linked,context,selected);
  assert.equal(d.draft_status,"draft_prepared",JSON.stringify(d));
  assert.equal(d.confirmed_stage,"progress");
  assert.equal(d.draft_prior_net_fils,0);
  assert.equal(d.draft_remaining_fils,700000);
  assert.equal(d.send_enabled,false);
  assert.equal(guideErpInvoice(a,ctx,selected).draft_status,"draft_prepared");
  for(const stage of ["final","standalone"])assert.equal(guideErpInvoice(linked,context,{...selected,stage}).draft_status,"blocked");
  assert.equal(guideErpInvoice(linked,{...context,historyComplete:false},selected).draft_status,"blocked");
});

test("fully credited earlier normal invoice does not consume the quotation balance",()=>{
  const cancelled={...a,kind:"invoice",billing_mode:"copy",quote_id:id(95),family_id:id(96),_einvoice_removed:true,_einvoice_credited:true,_einvoice_full_credit:true,_einvoice_credit_created_at:"2026-12-11T07:00:00Z",_einvoice_credit_date:"2026-12-11"};
  const next={...b,quote_id:id(95),family_id:id(96),prior_net_fils:0};
  const context={...ctx,history:[cancelled,next],historyComplete:true};
  const selected={...options,stage:"advance",prior_ids:[]};
  const d=guideErpInvoice(next,context,selected);
  assert.equal(d.draft_status,"draft_prepared",JSON.stringify(d));
  assert.equal(d.reversed_history_count,1);
  assert.equal(d.draft_prior_net_fils,0);
  assert.equal(d.draft_remaining_fils,600000);
  for(const change of [{_einvoice_credited:false},{_einvoice_full_credit:false},{_einvoice_credit_created_at:"2026-12-13T07:00:00Z"},{_einvoice_credit_date:"2026-12-13"}]){
    assert.equal(guideErpInvoice(next,{...context,history:[{...cancelled,...change},next]},selected).draft_status,"blocked");
  }
  assert.equal(guideErpInvoice({...next,_einvoice_removed:true},context,selected).status,"blocked");
});

test("preview exposes current seller and buyer profiles without rewriting issued identity or relaxing validation",()=>{
  const changed={...ctx,currentSeller:{...seller,legal_name:"Updated company",address:"Updated street",trn:"199000000300003"},sellerProfile:{...ctx.sellerProfile,tin:"1234567897",licence_number:"TEST-TL",licence_authority:"Dubai"}};
  const d=guideErpInvoice(c,changed);
  assert.equal(d.seller_details.name,seller.legal_name);
  assert.equal(d.seller_details.address,seller.address);
  assert.equal(d.seller_details.current_name,"Updated company");
  assert.equal(d.seller_details.current_address,"Updated street");
  assert.equal(d.seller_details.tin,"1234567897");
  assert.equal(d.seller_details.suggested_tin,"1990000001");
  assert.equal(d.seller_details.licence_number,"TEST-TL");
  assert.equal(d.buyer_details.tin,p.tin);
  assert.equal(d.buyer_details.current_address,buyer.address);
  assert.ok(d.blockers.includes("seller_tin_review"));
  assert.equal(guideErpInvoice(c,changed,options).draft_status,"blocked");
  const missing={...c,company_snapshot:{...seller,address:""}};
  assert.ok(guideErpInvoice(missing,changed).blockers.includes("seller_identity_details"));
  assert.equal(missing.company_snapshot.address,"");
  assert.equal(d.send_enabled,false);
});
