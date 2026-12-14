import test from "node:test";
import assert from "node:assert/strict";
import {validLiveKey,expectedTin,readLiveAuthorization} from "./live_identity.mjs";
const attempt={expected_tin:"1990000001",external_id:"almaskan-live-demo"};
const token={access_token:"wat_live_fixture",external_id:attempt.external_id,tin:attempt.expected_tin,taxpayer_id:"txpay_demo",grant_id:"tgr_demo",scope:"invoices:read taxpayer:read"};
test("production mode cannot accept a test key or unconfirmed TIN",()=>{
 assert.equal(validLiveKey("pk_live_example"),true);
 assert.equal(validLiveKey("pk_test_example"),false);
 assert.equal(expectedTin({tin:"1990000001"},{trn:"199000000100003"}),"1990000001");
 assert.equal(expectedTin({tin:null},{trn:"199000000100003"}),null);
 assert.equal(expectedTin({tin:"1990000002"},{trn:"199000000100003"}),null);
});
test("live token is bound to expected company and strictly read-only scopes",()=>{
 assert.deepEqual(readLiveAuthorization(token,attempt),{taxpayer_id:"txpay_demo",grant_id:"tgr_demo",tin:"1990000001"});
 for(const patch of [{access_token:"wat_test_fixture"},{tin:"1990000002"},{external_id:"other"},{scope:"invoices:read taxpayer:read invoices:write"},{scope:"invoices:read"},{grant_id:"invalid"},{taxpayer_id:"invalid"}])assert.equal(readLiveAuthorization({...token,...patch},attempt),null);
});
