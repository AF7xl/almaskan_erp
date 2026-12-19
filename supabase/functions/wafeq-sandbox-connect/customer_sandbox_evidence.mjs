import {exactFils} from "./contract_reconciliation.mjs";
// Wafeq's documented sandbox buyer routes. Only synthetic buyers are used.
export const scenarioValues=["delivery","reporting_only","directory_unavailable"];
export function sandboxRoute(scenario,sellerTin){
  if(!scenarioValues.includes(scenario))return null;
  const buyer=scenario==="reporting_only"?"1999201000":scenario==="directory_unavailable"?"1999202000":sellerTin==="1999200000"?"1999200001":"1999200000";
  if(buyer===sellerTin)return null;
  return {buyer,expectedRecipient:scenario==="reporting_only"?"0235:9900000098":"0235:"+buyer,route:scenario};
}
export function checkValidation(v,http,saved,payload,route){
  const recognized=http===200&&v?.invoice_id===saved.invoice_number&&typeof v.valid==="boolean"&&Array.isArray(v.errors)&&Array.isArray(v.warnings);
  const codes=a=>a.slice(0,20).map(x=>typeof x?.code==="string"&&/^[A-Za-z0-9:_-]{1,100}$/.test(x.code)?x.code:"unknown");
  const errors=recognized?codes(v.errors):[],warnings=recognized?codes(v.warnings):[];
  const observedRoute=recognized&&["delivery","reporting_only","undeliverable","unconfirmed"].includes(v.route)?v.route:null;
  const valid=recognized&&route.route!=="directory_unavailable"&&v.valid&&v.errors.length===0&&v.warnings.length===0&&v.invoice_type_code===(saved.document_kind==="credit_note"?"381":"380")&&v.profile_execution_id==="00000000"&&v.route===route.route&&v.effective_recipient_id===route.expectedRecipient&&payload.customer.id==="0235:"+route.buyer;
  const expectedBlock=recognized&&route.route==="directory_unavailable"&&warnings.includes("smp_unavailable");
  return {valid,errors,warnings,observedRoute,outcome:valid?"validated":expectedBlock?"expected_directory_block":recognized?"validation_rejected":"validation_unavailable"};
}
const object=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
// Never use an ERP invoice number, amount or list position to select a document.
function unwrap(raw){
  const outer=object(raw);
  return object(outer?.document)??object(outer?.invoice)??object(outer?.data)??outer;
}
function providerIds(d){
  return [d?.document_id,d?.id,d?.invoice_id].filter(v=>typeof v==="string"&&v.startsWith("inv_"));
}
export function inspectDocument(raw,saved){
  const d=unwrap(raw);
  if(!d)return {reason:"invalid_response"};
  const ids=providerIds(d);
  const type=saved.document_kind==="credit_note"?"381":"380";
  if((d.document_id!=null&&d.document_id!==saved.document_id)||ids.some(id=>id!==saved.document_id)||
     (d.invoice_number!=null&&d.invoice_number!==saved.invoice_number)||
     (d.source_id!=null&&d.source_id!==saved.id)||
     (d.invoice_type_code!=null&&d.invoice_type_code!==type&&d.invoice_type_code!==Number(type))||
     (d.direction!=null&&d.direction!=="outbound")||
     (d.taxpayer_id!=null&&d.taxpayer_id!==saved.taxpayer_id))return {reason:"identity_conflict"};
  if(d.currency!=null&&d.currency!=="AED")return {reason:"currency_conflict"};
  // Prefer Wafeq's exact decimal string. Never round sub-fils or hide contradictory amounts.
  let total=d.total;
  if(d.total_exact!=null){
    if(typeof d.total_exact!=="string"||!/^\d{1,10}(?:\.\d{1,2}0*)?$/.test(d.total_exact))return {reason:"amount_conflict"};
    total=d.total_exact.replace(/(\.\d{2})0+$/,"$1");
    if(d.total!=null&&exactFils(total)!==exactFils(d.total))return {reason:"amount_conflict"};
  }
  if(!ids.includes(saved.document_id)||d.invoice_number!==saved.invoice_number||
     d.source_id!==saved.id||d.currency!=="AED"){
    if(total!=null&&exactFils(total)!==saved.total_fils)return {reason:"amount_conflict"};
    return {reason:"missing_identity"};
  }
  return {document:{...d,document_id:saved.document_id,total}};
}
export function strictDocument(raw,saved){
  return inspectDocument(raw,saved).document??null;
}
export function findOutbound(raw,saved){
  const candidates=[raw,raw?.items,raw?.invoices,raw?.results,raw?.data,raw?.data?.items,
    raw?.data?.invoices,raw?.data?.results].find(Array.isArray);
  if(!candidates||candidates.length>50)return {reason:"invalid_response"};
  const matches=candidates.filter(item=>providerIds(unwrap(item)).includes(saved.document_id));
  if(matches.length>1)return {reason:"duplicate_match"};
  return matches.length===1?inspectDocument(matches[0],saved):{reason:"not_found"};
}
const checks=["identity","currency","amounts","vat_category","line_amount","line_quantity","line_price","line_base_quantity","line_vat_category","line_vat_rate","seller","buyer","references","no_extra_charges"];
export function sanitizedXmlEvidence(raw,saved){
  const unavailable={status:"unavailable"};
  if(!object(raw)||!["matched","mismatch"].includes(raw.status))return unavailable;
  const values=Object.fromEntries(checks.map(k=>[k,raw.checks?.[k]===true]));
  const amounts=[raw.net_fils,raw.vat_fils,raw.total_fils];
  if(!amounts.every(x=>Number.isSafeInteger(x)&&x>=0))return raw.status==="mismatch"?{status:"mismatch",checks:values,verifier_version:2}:unavailable;
  const matched=raw.status==="matched"&&Object.values(values).every(Boolean)&&raw.net_fils===saved.net_fils&&raw.vat_fils===saved.vat_fils&&raw.total_fils===saved.total_fils&&raw.reference_count===0;
  return {status:matched?"matched":"mismatch",checks:values,net_fils:raw.net_fils,vat_fils:raw.vat_fils,total_fils:raw.total_fils,verifier_version:2};
}
