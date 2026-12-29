import assert from "node:assert/strict";
import {test} from "node:test";
import {reconnectAllowed,providerAccess} from "./connection_status.mjs";
test("only documented grant revocation allows a deliberate reconnect",()=>{
  assert.equal(providerAccess(200),"verified");
  assert.equal(reconnectAllowed({api_status:"rejected",http_status:403,grant_revoked:true}),true);
  for(const http of [401,403,404,429,500,503]){
    assert.equal(reconnectAllowed({api_status:providerAccess(http),http_status:http}),false);
  }
  assert.equal(reconnectAllowed({api_status:"unavailable"}),false);
  assert.equal(reconnectAllowed({api_status:"verified",http_status:200}),false);
});
