// Compare only explicitly identified, independently returned AED totals.
export function exactFils(value){
  if(typeof value!=="number"&&typeof value!=="string")return null;
  const s=String(value);
  if(!/^\d{1,10}(?:\.\d{1,2})?$/.test(s))return null;
  const [whole,frac=""]=s.split(".");
  const result=Number(whole)*100+Number(frac.padEnd(2,"0"));
  return Number.isSafeInteger(result)?result:null;
}
export function readContractTotal(raw,sample){
  const object=v=>v&&typeof v==="object"&&!Array.isArray(v)?v:null;
  const outer=object(raw);
  if(!outer)return {status:"unavailable",reason:"unexpected_response"};
  const document=object(outer.document)??object(outer.invoice)??object(outer.data)??outer;
  const ids=[document.document_id,document.id,document.invoice_id].filter(v=>typeof v==="string"&&v.startsWith("inv_"));
  if(!ids.includes(sample.document_id)||ids.some(v=>v!==sample.document_id)||(document.document_id!=null&&document.document_id!==sample.document_id)||document.invoice_number!==sample.invoice_number||(document.source_id!=null&&document.source_id!==(sample.source_id??sample.invoice_number)))return {status:"unavailable",reason:"identity_not_verified"};
  if(document.currency!=="AED")return {status:"unavailable",reason:"currency_not_verified"};
  const total=exactFils(document.total);
  if(total===null)return {status:"unavailable",reason:"provider_total_not_available"};
  return {status:total===sample.total_fils?"total_matched":"mismatch",observed_total_fils:total};
}
export const contractStages=["advance","progress","final"];
export function nextContractStage(rows){
  if(!Array.isArray(rows)||rows.length!==3||new Set(rows.map(r=>r.stage)).size!==3||new Set(rows.map(r=>r.batch_id)).size!==1)return null;
  for(const stage of contractStages){
    const r=rows.find(x=>x.stage===stage);
    if(!r)return null;
    if(r.status==="validated")return stage;
    if(r.status!=="accepted"||r.amount_status==="mismatch"||["failed","reporting_only"].includes(r.submission_status)||["failed","rejected","attention_required"].includes(r.delivery_status)||["failed","reporting_only"].includes(r.provider_document_status))return null;
  }
  return null;
}
