// Delivery and tax reporting are independent. Unknown tax status must never
// prevent recording a recognized delivery state or be interpreted as FTA success.
const deliveryStatuses=["queued","sending","retrying","sent","received_by_ap","forwarded","delivered_confirmed","rejected","failed","attention_required","not_applicable"];
export function objectValue(value:unknown):Record<string,unknown>|null{
  return value!==null&&typeof value==="object"&&!Array.isArray(value)?value as Record<string,unknown>:null;
}
type SampleIdentity={document_id:string|null;invoice_number:string;source_id?:string};
export type TrackingResult={reason:string|null;delivery_status?:string;tdd_status?:string|null;tax_reason?:string|null;observed_tax_status?:string;sandbox_tax_response?:string|null;provider_document_status?:string|null};
export function parseTracking(value:unknown,sample:SampleIdentity,requireId=false):TrackingResult{
  const outer=objectValue(value);
  if(!outer)return {reason:"unexpected_response"};
  const result=objectValue(outer.document)??objectValue(outer.invoice)??objectValue(outer.data)??outer;
  const ids=[result.document_id,result.id,result.invoice_id].filter(v=>typeof v==="string"&&v.startsWith("inv_"));
  if((result.document_id!=null&&result.document_id!==sample.document_id)||ids.some(v=>v!==sample.document_id)||(result.invoice_number!=null&&result.invoice_number!==sample.invoice_number)||(result.source_id!=null&&result.source_id!==(sample.source_id??sample.invoice_number)))return {reason:"identity_mismatch"};
  if(requireId&&!ids.includes(sample.document_id))return {reason:"document_not_matched"};
  const delivery=result.delivery_status,tdd=result.tdd_status;
  if(typeof delivery!=="string"||!deliveryStatuses.includes(delivery))return {reason:"delivery_status_missing_or_unknown"};
  const documentStatus=typeof result.status==="string"&&["queued","delivered","failed","reporting_only"].includes(result.status)?result.status:null;
  // The sandbox portal explicitly says all FTA answers are simulated.
  // Never set real-tax status to reported, even when the provider uses that word.
  const fields={reason:null,delivery_status:delivery,provider_document_status:documentStatus};
  if(tdd==="not_reported")return {...fields,tdd_status:"not_reported",sandbox_tax_response:"not_reported",tax_reason:null};
  if(tdd==="reported")return {...fields,tdd_status:null,sandbox_tax_response:"reported",tax_reason:null};
  // Only fixed, recognized status words may be exposed as diagnostics.
  const recognized=["reporting","reported","rejected","withdrawn","pending","queued","failed","not_applicable","disabled","skipped","simulated","not_started","unreported","not_required","not_enabled","not_submitted","NOT_REPORTED","NOT_APPLICABLE","REPORTED","PENDING"];
  return {...fields,tdd_status:null,sandbox_tax_response:null,tax_reason:tdd==null?"tax_status_not_returned":"unexpected_tax_status",...(tdd==null?{}:{observed_tax_status:typeof tdd==="string"&&recognized.includes(tdd)?tdd:"unrecognized"})};
}
