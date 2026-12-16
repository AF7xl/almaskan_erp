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
  let references=[],prior=null,remaining=null,stage=null,reversedCount=0;
  if(!row.quote_id||!id(row.family_id)||!historyComplete){
    add("contract_history_review");
  }else{
    const timestamp=Date.parse(row.issued_at);
    // A fully reversed document credited before this invoice was issued
    // no longer contributes to ERP billing. Removal alone is not a reversal.
    const reversed=x=>x.id!==row.id&&x.company_id===row.company_id&&x.project_id===row.project_id&&x.family_id===row.family_id&&x._einvoice_credited===true&&x._einvoice_full_credit===true&&Number.isFinite(Date.parse(x._einvoice_credit_created_at))&&Date.parse(x._einvoice_credit_created_at)>=Date.parse(x.issued_at)&&Date.parse(x._einvoice_credit_created_at)<timestamp&&typeof x._einvoice_credit_date==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(x._einvoice_credit_date)&&x._einvoice_credit_date<=issue;
    const effective=history.filter(x=>!reversed(x));
    reversedCount=history.length-effective.length;
    const preceding=effective.filter(x=>x.id!==row.id&&Date.parse(x.issued_at)<timestamp);
    const bad=effective.some(x=>x.id!==row.id&&(!Number.isFinite(Date.parse(x.issued_at))||Date.parse(x.issued_at)===timestamp||x.company_id!==row.company_id||x.project_id!==row.project_id||x.quote_id!==row.quote_id||x.family_id!==row.family_id||x._einvoice_removed||x._einvoice_credited||x.kind!=="tax_invoice"||x.billing_mode!=="tax_percent"||x.taxable_base_fils!==base||x.company_snapshot?.trn!==seller.trn||x.customer_snapshot?.id!==buyer.id||x.customer_snapshot?.trn!==buyer.trn||x.customer_snapshot?.name!==buyer.name));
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
  if(reversedCount>0)add("prior_credit_einvoice_review");
  add("scope_and_tax_review");
  add("due_date_review");
  add("production_identity_review");
  return {status:"prepared_locally",send_enabled:false,invoice_number:row.invoice_number,issue_date:issue,supply_date:row.supply_date,net_fils:net,vat_fils:tax,total_fils:total,base_fils:base,previous_net_fils:prior,remaining_fils:remaining,suggested_stage:stage,line,reference_count:references.length,references,reversed_history_count:reversedCount,buyer_tin_suggested:!!suggestedTin,buyer_address_available:buyerAddress,blockers};
}

// Guide data is private to the authenticated ERP user. It is not verified
// taxpayer information and does not authorize provider submission.
function eligiblePrior(row,prior){
  const f=mapPercentageFinancials(prior);
  return f.ok&&prior.id!==row.id&&prior.company_id===row.company_id&&prior.project_id===row.project_id&&prior.taxable_base_fils===row.taxable_base_fils&&prior.company_snapshot?.trn===row.company_snapshot?.trn&&prior.customer_snapshot?.id===row.customer_snapshot?.id&&prior.customer_snapshot?.trn===row.customer_snapshot?.trn&&prior.customer_snapshot?.name===row.customer_snapshot?.name&&Date.parse(prior.issued_at)<Date.parse(row.issued_at)&&!!text(prior.invoice_number)&&prior.invoice_number!==row.invoice_number;
}
const calendar=v=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
export function guideErpInvoice(row,context,options=null){
  const preview=buildErpInvoicePreview(row,context);
  if(preview.status!=="prepared_locally")return preview;
  const buyer=row.customer_snapshot??{},seller=row.company_snapshot??{},p=context.buyerProfile??{};
  const s=context.sellerProfile??{},cs=context.currentSeller??{},cb=context.currentBuyer??{};
  const party=(saved,current,profile,nameKey)=>({
    name:saved[nameKey]??"",address:saved.address??"",trn:saved.trn??"",
    current_name:current[nameKey]??"",current_address:current.address??"",current_trn:current.trn??"",
    tin:profile.tin??"",suggested_tin:suggestTin(saved.trn),
    street:profile.street??"",city:profile.city??"",emirate:profile.emirate??"",
    licence_number:profile.licence_number??"",licence_authority:profile.licence_authority??""
  });
  const candidates=(context.manualCandidates??[]).filter(x=>eligiblePrior(row,x));
  const linked=!!row.quote_id;
  const guide={...preview,guide_version:1,history_mode:linked?"linked":"manual",history_candidates_complete:context.manualCandidatesComplete===true,prior_candidates:linked?[]:candidates.map(x=>({id:x.id,invoice_number:x.invoice_number,issue_date:date(x.issued_at),net_fils:x.net_fils})),buyer_details:party(buyer,cb,p,"name"),seller_details:party(seller,cs,s,"legal_name")};
  if(options===null)return guide;
  const fail=(reason,remaining=[])=>({...guide,draft_status:"blocked",draft_reason:reason,draft_requirements:remaining});
  if(!options||typeof options!=="object"||Array.isArray(options)||!calendar(options.due_date)||!calendar(preview.issue_date)||options.due_date<preview.issue_date)return fail("invalid_due_date");
  if(options.scope_confirmed!==true||options.history_confirmed!==true||options.details_confirmed!==true)return fail("confirm_preparation");
  const stages=["advance","progress","final","standalone"];
  if(!stages.includes(options.stage))return fail("select_billing_stage");
  if(!Array.isArray(options.prior_ids)||options.prior_ids.length>20||new Set(options.prior_ids).size!==options.prior_ids.length||!options.prior_ids.every(id))return fail("invalid_prior_selection");
  let prior=preview.previous_net_fils,refs=preview.references;
  if(linked){
    if(options.prior_ids.length||prior===null||preview.blockers.includes("contract_history_review"))return fail("contract_history_review");
  }else{
    if(context.manualCandidatesComplete!==true)return fail("contract_history_review");
    const selected=options.prior_ids.map(key=>candidates.find(x=>x.id===key));
    if(selected.some(x=>!x))return fail("invalid_prior_selection");
    const ordered=selected.sort((a,b)=>Date.parse(a.issued_at)-Date.parse(b.issued_at)||a.id.localeCompare(b.id));
    if(new Set(ordered.map(x=>x.invoice_number)).size!==ordered.length)return fail("invalid_prior_selection");
    prior=ordered.reduce((sum,x)=>sum+x.net_fils,0);
    refs=ordered.map(x=>({invoice_number:x.invoice_number,issue_date:date(x.issued_at)}));
  }
  const remaining=preview.base_fils-prior-preview.net_fils;
  if(!Number.isSafeInteger(prior)||prior<0||remaining<0)return fail("overbilling");
  // The first partial billing may be an advance OR completed-work progress.
  // The user classifies its purpose; financial history still controls the
  // allowed totals. This is a local draft, never authorization to transmit.
  const stage=options.stage;
  if((stage==="advance"&&(prior!==0||remaining<=0))||(stage==="standalone"&&(prior!==0||remaining!==0))||(stage==="progress"&&remaining<=0)||(stage==="final"&&(prior<=0||remaining!==0)))return fail("stage_history_mismatch");
  // User confirmations here are provisional only. No verified-identity or
  // verified-history flags are fabricated to satisfy the production mapper.
  const localFields=preview.blockers.filter(x=>!["contract_history_review","prior_einvoice_confirmation","prior_credit_einvoice_review","scope_and_tax_review","due_date_review","production_identity_review"].includes(x));
  if(localFields.length)return fail("complete_party_details",localFields);
  const buyerTin=p.tin||suggestTin(buyer.trn),sellerTin=suggestTin(seller.trn);
  if(!buyerTin||buyerTin===sellerTin||!sellerTin)return fail("buyer_tin_review");
  if(!text(row.invoice_number)||text(row.invoice_number).length>64||!calendar(row.supply_date)||!id(row.id)||!text(buyer.name)||buyer.name.length>250||!text(p.street)||p.street.length>250||!text(p.city)||p.city.length>100)return fail("document_date_or_number");
  const licence=text(p.licence_number),authority=text(p.licence_authority);
  const draft={invoice_number:row.invoice_number,source_id:row.id,issue_date:preview.issue_date,due_date:options.due_date,currency:"AED",customer:{id:"0235:"+buyerTin,name:buyer.name,vat_number:buyer.trn,address:{street:p.street,city:p.city,country:"AE",country_subentity:p.emirate},...(licence?{legal_registration:{type:"TL",id:licence,authority}}:{})},line_items:[preview.line],...(refs.length?{preceding_invoices:refs}:{})};
  // This is an unsaved, NON-TRANSMITTABLE draft of the tested JSON format.
  // No actual ASP taxpayer match, external history or legal scope established.
  return {...guide,draft_status:"draft_prepared",draft,confirmed_stage:stage,draft_prior_net_fils:prior,draft_remaining_fils:remaining,send_enabled:false,draft_requirements:["production_identity_review","scope_and_tax_review",...(refs.length?["prior_einvoice_confirmation"]:[]),...(preview.reversed_history_count>0?["prior_credit_einvoice_review"]:[]),...(!linked?["contract_history_review"]:[])]};
}
