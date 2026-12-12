import test from "node:test";
import assert from "node:assert/strict";
import {exactFils,readContractTotal,nextContractStage} from "./contract_reconciliation.mjs";
const sample={document_id:"inv_test",invoice_number:"ERP-MAP-TEST",total_fils:315000};
const doc={document_id:"inv_test",invoice_number:"ERP-MAP-TEST",currency:"AED",total:"3150.00"};
test("only independently returned exact AED total is compared",()=>{
  assert.deepEqual(readContractTotal(doc,sample),{status:"total_matched",observed_total_fils:315000});
  assert.deepEqual(readContractTotal({document:{...doc,total:"3150.01"}},sample),{status:"mismatch",observed_total_fils:315001});
  for(const x of [{...doc,total:null},{...doc,total:"3150.001"},{...doc,currency:"USD"},{...doc,invoice_number:"OTHER"},{...doc,document_id:"inv_other"},{...doc,id:"inv_other"},{...doc,source_id:"OTHER"}])assert.equal(readContractTotal(x,sample).status,"unavailable");
  assert.equal(exactFils("3,150.00"),null);
  assert.equal(exactFils("0.01"),1);
});
test("ordered submission blocks uncertain, mismatched and failed stages",()=>{
  const rows=["advance","progress","final"].map(stage=>({stage,batch_id:"one",status:"validated"}));
  assert.equal(nextContractStage(rows),"advance");
  rows[0].status="submitting";assert.equal(nextContractStage(rows),null);
  rows[0].status="accepted";rows[0].submission_status="queued";assert.equal(nextContractStage(rows),"progress");
  rows[0].amount_status="mismatch";assert.equal(nextContractStage(rows),null);
  rows[0].amount_status="total_matched";rows[1].status="accepted";rows[1].submission_status="failed";assert.equal(nextContractStage(rows),null);
  rows[1].submission_status="queued";assert.equal(nextContractStage(rows),"final");
  assert.equal(nextContractStage(rows.slice(0,2)),null);
  rows[2].batch_id="different";assert.equal(nextContractStage(rows),null);
});
