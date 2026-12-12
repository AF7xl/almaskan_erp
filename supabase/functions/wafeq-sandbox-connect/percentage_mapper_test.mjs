import test from "node:test";
import assert from "node:assert/strict";
import {mapPercentageInvoice,suggestTin} from "./percentage_mapper.mjs";
const seller={legal_name:"Fictional Seller",trn:"199000000100003"};
const buyer={name:"Fictional Buyer",trn:"199000000200003"};
const profile={confirmedName:buyer.name,confirmedTrn:buyer.trn,street:"Synthetic Street",city:"Dubai",emirate:"DXB"};
const ctx={scope:"uae_standard_rated_service",scopeConfirmed:true,historyConfirmed:true,identityConfirmed:true,registeredSellerName:seller.legal_name,registeredSellerTrn:seller.trn,registeredSellerTin:"1990000001",buyerProfile:profile,issueDate:"2026-12-12",dueDate:"2027-01-11",precedingInvoices:[]};
const invoice=(n,p,amount,subject)=>({id:"erp-test-"+n,invoice_number:n,status:"issued",kind:"tax_invoice",billing_mode:"tax_percent",issued_at:"2026-12-12T06:00:00Z",supply_date:"2026-12-12",subject,installment_percent:p,taxable_base_fils:1000000,net_fils:amount,vat_fils:amount/20,total_fils:amount+amount/20,company_snapshot:seller,customer_snapshot:buyer,lines:[{description:"Gypsum work allocation",quantity:100,rate:100,charge_fils:amount,line_vat_fils:amount/20}]});
const advance=invoice("ADV-TEST",30,300000,"Advance amount");
const progress=invoice("PROG-TEST",40,400000,"Progress amount");
const final=invoice("FINAL-TEST",30,300000,"Final payment");
const reference=r=>({invoice_number:r.invoice_number,issue_date:"2026-12-12",net_fils:r.net_fils,verified:true,sameSupply:true,taxCategory:"S"});
test("advance, progress and final map exact billed amounts with previous references",()=>{
  const a=mapPercentageInvoice(advance,{...ctx,stage:"advance"});
  const p=mapPercentageInvoice(progress,{...ctx,stage:"progress",precedingInvoices:[reference(advance)]});
  const f=mapPercentageInvoice(final,{...ctx,stage:"final",precedingInvoices:[reference(advance),reference(progress)]});
  for(const r of [a,p,f])assert.equal(r.ok,true,JSON.stringify(r));
  assert.deepEqual([a,p,f].map(r=>r.expected.total_fils),[315000,420000,315000]);
  assert.equal([a,p,f].reduce((s,r)=>s+r.expected.total_fils,0),1050000);
  assert.equal(f.expected.remaining_fils,0);
  assert.equal(f.payload.line_items[0].unit_price,3000);
  assert.equal(f.payload.line_items[0].quantity,1);
  assert.equal(f.payload.preceding_invoices.length,2);
  assert.equal(f.payload.customer.id,"0235:1990000002");
  for(const key of ["paid_amount","prepaid_amount","seller","total","invoice_type_code"])assert.ok(!(key in f.payload));
});
test("strict rejection of mismatch, unverifiable scope, dates, cancellation, unsupported mode, tax group and missing history",()=>{
  const c={...ctx,stage:"advance"};
  for(const r of [
    {...advance,net_fils:300001},{...advance,vat_fils:15001,total_fils:315001},{...advance,installment_percent:40},
    {...advance,_einvoice_credited:true},{...advance,_einvoice_removed:true},{...advance,billing_mode:"items"},
    {...advance,lines:[{...advance.lines[0],charge_fils:1}]},{...advance,supply_date:"2026-02-30"},
  ])assert.equal(mapPercentageInvoice(r,c).ok,false);
  for(const x of [{scopeConfirmed:false},{historyConfirmed:false},{identityConfirmed:false},{registeredSellerTin:"1990000099"},{buyerProfile:{...profile,tin:"1990000099"}},{buyerProfile:{...profile,street:""}},{dueDate:"2026-12-11"}])assert.equal(mapPercentageInvoice(advance,{...c,...x}).ok,false);
  assert.equal(mapPercentageInvoice(final,{...ctx,stage:"final",precedingInvoices:[reference(advance)]}).ok,false);
  assert.equal(mapPercentageInvoice(final,{...ctx,stage:"final",precedingInvoices:[reference(advance),reference(advance)]}).ok,false);
});
test("TIN suggestion requires correctly formatted VAT TRN, not verification",()=>{
  assert.equal(suggestTin("199000000200003"),"1990000002");
  assert.equal(suggestTin("125784857485120"),null);
  assert.equal(suggestTin(""),null);
});
