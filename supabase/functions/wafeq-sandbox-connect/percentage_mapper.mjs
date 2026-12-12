// Restricted UAE standard-rated percentage tax invoice conversion.
// No IO and no permission to transmit. Production requires a separately
// authorized, immutable identity and billing-history snapshot.
const text=(v,max)=>typeof v==="string"&&v.trim().length>0&&v.trim().length<=max?v.trim():null;
const fils=v=>Number.isSafeInteger(v)&&v>=0&&v<=1000000000000;
const rounded=(n,d)=>(n+d/2n)/d;
const vat=n=>Number(rounded(BigInt(n)*5n,100n));
const date=v=>typeof v==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&!isNaN(Date.parse(v))&&new Date(v).toISOString().slice(0,10)===v;
const tin=v=>typeof v==="string"&&/^1\d{9}$/.test(v);
const trn=v=>typeof v==="string"&&/^1\d{12}03$/.test(v);
const emirates=new Set(["AUH","DXB","SHJ","AJM","UAQ","RAK","FUJ"]);
export function suggestTin(value){
  return trn(value)?value.slice(0,10):null;
}
// Shared financial conversion. Deliberately independent of identity and
// supply-history confirmation; a valid result alone is never send approval.
export function mapPercentageFinancials(row){
  const fail=code=>({ok:false,code});
  if(!row||row.status!=="issued"||row.kind!=="tax_invoice"||row.billing_mode!=="tax_percent"||row._einvoice_removed===true||row._einvoice_credited===true)return fail("unsupported_document");
  const subject=text(row.subject,800);
  if(!subject)return fail("missing_document_fields");
  const base=row.taxable_base_fils,net=row.net_fils,tax=row.vat_fils,total=row.total_fils;
  if(![base,net,tax,total].every(fils)||base<=0||net<=0||net>base||net+tax!==total||vat(net)!==tax)return fail("totals_mismatch");
  const rawPercent=String(row.installment_percent??"");
  if(!/^\d{1,3}(?:\.\d{1,2})?$/.test(rawPercent))return fail("invalid_percentage");
  const [whole,frac=""]=rawPercent.split(".");
  const pct=Number(whole)*100+Number(frac.padEnd(2,"0"));
  if(pct<=0||pct>10000||Number(rounded(BigInt(base)*BigInt(pct),10000n))!==net)return fail("percentage_mismatch");
  if(!Array.isArray(row.lines)||row.lines.length===0||row.lines.length>1000)return fail("invalid_lines");
  let lineNet=0,lineVat=0;
  for(const line of row.lines){
    if(!line||!text(line.description,1024)||!fils(line.charge_fils)||!fils(line.line_vat_fils))return fail("invalid_lines");
    lineNet+=line.charge_fils;lineVat+=line.line_vat_fils;
    if(!fils(lineNet)||!fils(lineVat))return fail("invalid_lines");
  }
  if(lineNet!==net||lineVat!==tax)return fail("line_reconciliation_failed");
  const description=rawPercent.replace(/(\.\d*?)0+$/,"$1").replace(/\.$/,"")+"% "+subject;
  return {ok:true,base,net,tax,total,rawPercent,line:{description,quantity:1,unit_code:"E48",unit_price:net/100,tax_category:"S",tax_percent:5}};
}
export function mapPercentageInvoice(row,context){
  const fail=code=>({ok:false,code});
  if(!row||!context||row.status!=="issued"||row.kind!=="tax_invoice"||row.billing_mode!=="tax_percent"||row._einvoice_removed===true||row._einvoice_credited===true)return fail("unsupported_document");
  if(context.scope!=="uae_standard_rated_service"||context.scopeConfirmed!==true||context.historyConfirmed!==true||context.identityConfirmed!==true)return fail("review_required");
  if(!["advance","progress","final","standalone"].includes(context.stage))return fail("billing_stage_required");
  const number=text(row.invoice_number,64),source=text(row.id,100),subject=text(row.subject,800);
  if(!number||!source||!subject)return fail("missing_document_fields");
  const issue=context.issueDate,due=context.dueDate;
  const timestamp=typeof row.issued_at==="string"?Date.parse(row.issued_at):NaN;
  if(!Number.isFinite(timestamp)||!date(issue)||new Date(timestamp+4*3600000).toISOString().slice(0,10)!==issue||!date(due)||due<issue||!date(row.supply_date))return fail("date_review_required");
  const financial=mapPercentageFinancials(row);
  if(!financial.ok)return financial;
  const {base,net,tax,total}=financial;
  // Seller identity comes from the verified taxpayer, not the payload.
  const seller=row.company_snapshot,buyer=row.customer_snapshot,profile=context.buyerProfile;
  if(!seller||!buyer||!profile||!trn(seller.trn)||seller.trn!==context.registeredSellerTrn||!text(seller.legal_name,250)||seller.legal_name!==context.registeredSellerName||!tin(context.registeredSellerTin)||context.registeredSellerTin!==suggestTin(seller.trn))return fail("seller_identity_review");
  if(!trn(buyer.trn)||!text(buyer.name,250)||buyer.name!==profile.confirmedName||buyer.trn!==profile.confirmedTrn)return fail("buyer_identity_review");
  // This version supports ordinary, independently VAT-registered entities.
  // A differing TIN or tax group requires a separate identity model.
  const buyerTin=profile.tin||suggestTin(buyer.trn);
  if(!tin(buyerTin)||buyerTin!==suggestTin(buyer.trn)||buyerTin===context.registeredSellerTin)return fail("buyer_tin_review");
  if(!text(profile.street,250)||!text(profile.city,100)||!emirates.has(profile.emirate))return fail("buyer_address_review");
  const licence=text(profile.licence_number,100),authority=text(profile.licence_authority,200);
  if(Boolean(licence)!==Boolean(authority)||(profile.licence_number&&!licence)||(profile.licence_authority&&!authority))return fail("licence_review");
  const prior=context.precedingInvoices;
  if(!Array.isArray(prior)||prior.length>100)return fail("history_review");
  let previousNet=0;
  const seen=new Set(),references=[];
  for(const ref of prior){
    if(!ref||ref.verified!==true||ref.sameSupply!==true||ref.taxCategory!=="S"||!text(ref.invoice_number,64)||ref.invoice_number===number||seen.has(ref.invoice_number)||!date(ref.issue_date)||ref.issue_date>issue||!fils(ref.net_fils)||ref.net_fils===0)return fail("history_review");
    seen.add(ref.invoice_number);previousNet+=ref.net_fils;
    if(!fils(previousNet))return fail("history_review");
    references.push({invoice_number:ref.invoice_number,issue_date:ref.issue_date});
  }
  if(previousNet+net>base)return fail("overbilling");
  if(context.stage==="advance"&&(prior.length!==0||net>=base))return fail("history_review");
  if(context.stage==="standalone"&&(prior.length!==0||net!==base))return fail("history_review");
  if(context.stage==="progress"&&(prior.length===0||previousNet+net>=base))return fail("history_review");
  if(context.stage==="final"&&(prior.length===0||previousNet+net!==base))return fail("history_review");
  // The ERP's tax-percent PDF is one service charge. The stored allocation
  // lines may reflect contract quantities; do not transmit those quantities
  // as if they were newly billed. One service unit reflects that printed charge.
  const customer={id:"0235:"+buyerTin,name:buyer.name,vat_number:buyer.trn,address:{street:profile.street,city:profile.city,country:"AE",country_subentity:profile.emirate},...(licence?{legal_registration:{type:"TL",id:licence,authority}}:{})};
  const payload={invoice_number:number,source_id:source,issue_date:issue,due_date:due,currency:"AED",customer,line_items:[financial.line],...(references.length?{preceding_invoices:references}:{})};
  // No totals or seller in the Wafeq request; Wafeq calculates its own.
  return {ok:true,payload,expected:{net_fils:net,vat_fils:tax,total_fils:total,previous_net_fils:previousNet,remaining_fils:base-previousNet-net}};
}
