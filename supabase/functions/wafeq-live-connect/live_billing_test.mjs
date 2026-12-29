import {test} from "node:test";
import assert from "node:assert/strict";
import {paidComplete} from "./live_billing.mjs";
const valid={company_id:42,state:"active",plan_code:"complete",amount_fils:44900,currency:"AED",live_billing_eligible:true};
test("only current paid Complete in the requested company qualifies",()=>{
  assert.equal(paidComplete(valid,42),true);
  for(const update of [{company_id:43},{company_id:"42"},{state:"trial"},{state:"complimentary"},{state:"billing_review"},{state:"expired"},{state:"grace"},{plan_code:"standard"},{amount_fils:39900},{amount_fils:"44900"},{currency:"USD"},{live_billing_eligible:false},{live_billing_eligible:"true"}])
    assert.equal(paidComplete({...valid,...update},42),false,JSON.stringify(update));
  assert.equal(paidComplete(null,42),false);
  assert.equal(paidComplete(valid,0),false);
});
