import test from "node:test";
import assert from "node:assert/strict";
import {syntheticErpDraft} from "./synthetic_erp_draft.mjs";
import {readContractTotal} from "./contract_reconciliation.mjs";
const id="aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
test("guided mapper produces fixed fictional invoice, exact rounding and stable payload",()=>{
  const one=syntheticErpDraft("1998734352",id,Date.parse("2026-12-14T20:30:00Z"));
  assert.deepEqual(one,syntheticErpDraft("1998734352",id,Date.parse(one.payload.issue_date+"T00:00:00Z")));
  assert.equal(one.payload.source_id,id);
  assert.equal(one.payload.invoice_number,"ERP-GUIDE-"+id);
  assert.equal(one.payload.line_items[0].unit_price,1234.57);
  assert.equal(one.total_fils,129630);
  assert.equal(one.vat_fils,6173);
  assert.equal(one.payload.due_date,"2027-01-14");
  assert.equal(one.payload.customer.id,"0235:1999200000");
  assert.throws(()=>syntheticErpDraft("bad",id,Date.now()));
  assert.throws(()=>syntheticErpDraft("1998734352","not-id",Date.now()));
});
test("total reconciliation checks exact synthetic source UUID",()=>{
  const sample={source_id:id,invoice_number:"ERP-GUIDE-"+id,document_id:"inv_test",total_fils:129630};
  const data={document:{id:"inv_test",invoice_number:sample.invoice_number,source_id:id,currency:"AED",total:"1296.30"}};
  assert.equal(readContractTotal(data,sample).status,"total_matched");
  assert.equal(readContractTotal({...data,document:{...data.document,source_id:"other"}},sample).reason,"identity_not_verified");
});
