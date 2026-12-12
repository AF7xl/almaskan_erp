import {mapPercentageFinancials,suggestTin} from "./percentage_mapper.mjs";
const date=v=>typeof v==="string"&&Number.isFinite(Date.parse(v))?new Date(Date.parse(v)+4*3600000).toISOString().slice(0,10):null;
const text=v=>typeof v==="string"?v.trim():"";
const id=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
const emirates=["AUH","DXB","SHJ","AJM","UAQ","RAK","FUJ"];
// Local read-only preview. Nothing returned here is eligible for transmission.
// Seller identity, supply classification, due date and external history must
// be verified separately. Do not promote a local preview into a send payload.
export function buildErpInvoicePreview(row,{history=[],historyComplete=false,sellerProfile=null,buyerProfile=null,currentBuyer=null}={}){
  const converted=mapPercentageFinancials(row);
  if(!converted.ok)return {status:"blocked",reason:converted.code,send_enabled:false};
  const {base,net,tax,total,line}=converted;
  const blockers=[];
  const add=(code)=>{if(!blockers.includes(code))blockers.push(code);};
  const seller=row.company_snapshot??{},buyer=row.customer_snapshot??{};
  const issue=date(row.issued_at);
  if(!text(row.invoice_number)||!issue||!/^\d{4}-\d{2}-\d{2}$/.test(row.supply_date??""))add("document_date_or_number");
  if(!text(seller.legal_name)||!text(seller.address)||!suggestTin(seller.trn))add("seller_identity_details");
  if(!sellerProfile||!text(sellerProfile.street)||!text(sellerProfile.city)||!emirates.includes(sellerProfile.emirate))add("seller_structured_address");
  if(sellerProfile?.tin&&sellerProfile.tin!==suggestTin(seller.trn))add("seller_tin_review");
  if(!text(buyer.name)||!text(buyer.address)||!suggestTin(buyer.trn))add("buyer_identity_details");
  const sameBuyer=currentBuyer&&currentBuyer.id===buyer.id&&currentBuyer.name===buyer.name&&currentBuyer.trn===buyer.trn&&currentBuyer.address===buyer.address&&currentBuyer.customer_type==="company";
  if(!sameBuyer)add("buyer_snapshot_review");
  const suggestedTin=suggestTin(buyer.trn);
  if(buyerProfile?.tin&&buyerProfile.tin!==suggestedTin)add("buyer_tin_review");
  const buyerAddress=!!sameBuyer&&!!buyerProfile&&!!text(buyerProfile.street)&&!!text(buyerProfile.city)&&emirates.includes(buyerProfile.emirate);
  if(!buyerAddress)add("buyer_structured_address");
  if(!!text(buyerProfile?.licence_number)!==!!text(buyerProfile?.licence_authority))add("buyer_licence_review");
  let references=[],prior=null,remaining=null,stage=null;
  if(!row.quote_id||!id(row.family_id)||!historyComplete){
    add("contract_history_review");
  }else{
    const timestamp=Date.parse(row.issued_at);
    const preceding=history.filter(x=>x.id!==row.id&&Date.parse(x.issued_at)<timestamp);
    const bad=history.some(x=>x.id!==row.id&&(!Number.isFinite(Date.parse(x.issued_at))||Date.parse(x.issued_at)===timestamp||x.company_id!==row.company_id||x.project_id!==row.project_id||x.quote_id!==row.quote_id||x.family_id!==row.family_id||x._einvoice_removed||x._einvoice_credited||x.kind!=="tax_invoice"||x.billing_mode!=="tax_percent"||x.taxable_base_fils!==base||x.company_snapshot?.trn!==seller.trn||x.customer_snapshot?.id!==buyer.id||x.customer_snapshot?.trn!==buyer.trn||x.customer_snapshot?.name!==buyer.name));
    const seen=new Set();
    let sum=0,valid=!bad&&history.filter(x=>x.id===row.id).length===1;
    for(const previous of preceding){
      const p=mapPercentageFinancials(previous),day=date(previous.issued_at);
      if(!p.ok||!day||!text(previous.invoice_number)||previous.invoice_number===row.invoice_number||seen.has(previous.invoice_number)){valid=false;break;}
      seen.add(previous.invoice_number);sum+=p.net;
      if(!Number.isSafeInteger(sum)||sum>base){valid=false;break;}
      references.push({invoice_number:previous.invoice_number,issue_date:day});
    }
    if(!valid||row.prior_net_fils!==sum||sum+net>base){references=[];add("contract_history_review");}
    else{prior=sum;remaining=base-sum-net;stage=sum===0?(remaining===0?"standalone":"advance"):(remaining===0?"final":"progress");}
  }
  // A local reference is not proof that the earlier e-invoice was transmitted.
  if(references.length)add("prior_einvoice_confirmation");
  add("scope_and_tax_review");
  add("due_date_review");
  add("production_identity_review");
  return {status:"prepared_locally",send_enabled:false,invoice_number:row.invoice_number,issue_date:issue,supply_date:row.supply_date,net_fils:net,vat_fils:tax,total_fils:total,base_fils:base,previous_net_fils:prior,remaining_fils:remaining,suggested_stage:stage,line,reference_count:references.length,references,buyer_tin_suggested:!!suggestedTin,buyer_address_available:buyerAddress,blockers};
}
