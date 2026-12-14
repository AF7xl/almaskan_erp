import {readContractTotal} from "./contract_reconciliation.mjs";
const object=v=>v!==null&&typeof v==="object"&&!Array.isArray(v)?v:null;
export function readSubmissionReceipt(http,raw){
  const v=object(raw);
  if(!v||typeof v.document_id!=="string"||!/^inv_[A-Za-z0-9_-]{1,100}$/.test(v.document_id))return null;
  if(!(http===202&&["queued","reporting_only"].includes(v.status)||http===200&&["delivered","failed"].includes(v.status)))return null;
  return {document_id:v.document_id,status:v.status};
}
export function matchRecoveredDocument(raw,sample,documentId){
  const outer=object(raw);
  if(!outer)return false;
  const d=object(outer.document)??object(outer.invoice)??object(outer.data)??outer;
  // Require source identity in recovery, even when ordinary tracking accepts
  // a provider response that omits it. A missing field is not proof.
  if(d.source_id!==sample.source_id||d.invoice_number!==sample.invoice_number)return false;
  return readContractTotal(raw,{...sample,document_id:documentId}).status==="total_matched";
}
