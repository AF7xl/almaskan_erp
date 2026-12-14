import test from "node:test";
import assert from "node:assert/strict";
import {readSubmissionReceipt,matchRecoveredDocument} from "./submission_recovery.mjs";
const sample={source_id:"synthetic-source",invoice_number:"ERP-GUIDE-test",total_fils:129630};
const doc={document_id:"inv_123",source_id:sample.source_id,invoice_number:sample.invoice_number,currency:"AED",total:"1296.30"};
test("receipt must be a recognized original acceptance with a valid id",()=>{
  assert.deepEqual(readSubmissionReceipt(202,{status:"queued",document_id:"inv_123"}),{status:"queued",document_id:"inv_123"});
  assert.deepEqual(readSubmissionReceipt(200,{status:"failed",document_id:"inv_123"}),{status:"failed",document_id:"inv_123"});
  for(const http of [404,409,503])assert.equal(readSubmissionReceipt(http,{status:"queued",document_id:"inv_123"}),null);
  assert.equal(readSubmissionReceipt(202,{status:"delivered",document_id:"inv_123"}),null);
  assert.equal(readSubmissionReceipt(202,{status:"queued",document_id:"../invalid"}),null);
});
test("recovery requires independently matching document, source, number, currency and exact total",()=>{
  assert.equal(matchRecoveredDocument({document:doc},sample,"inv_123"),true);
  for(const patch of [{source_id:null},{source_id:"another"},{invoice_number:"another"},{currency:"USD"},{total:"1296.31"},{document_id:"inv_other"},{id:"inv_other"}]){
    assert.equal(matchRecoveredDocument({...doc,...patch},sample,"inv_123"),false);
  }
});
