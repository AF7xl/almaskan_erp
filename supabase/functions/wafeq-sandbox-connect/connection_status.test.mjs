import assert from "node:assert/strict";
import {test} from "node:test";
import {reconnectAllowed,providerAccess} from "./connection_status.mjs";
test("only verified provider access displays connected; grant refusal allows a deliberate reconnect",()=>{
  assert.equal(providerAccess(200),"verified");
  for(const http of [403,404])assert.equal(reconnectAllowed({api_status:providerAccess(http),http_status:http}),true);
  for(const http of [401,429,500,503])assert.equal(reconnectAllowed({api_status:providerAccess(http),http_status:http}),false);
  assert.equal(reconnectAllowed({api_status:"unavailable"}),false);
  assert.equal(reconnectAllowed({api_status:"verified",http_status:200}),false);
});
