import test from "node:test";
import assert from "node:assert/strict";
import {SandboxBackendFailure,backendFetch,backendJson,diagnostic} from "./backend_diagnostics.mjs";

test("missing schema is classified without exposing database messages",async()=>{
  const response=Response.json({code:"PGRST205",message:"private_row_data",details:"secret"},{status:404});
  await assert.rejects(backendJson("rest_erp_wafeq_sandbox_connections",response),error=>{
    assert.deepEqual(diagnostic(error),{stage:"rest_erp_wafeq_sandbox_connections",reason:"http",http:404,code:"PGRST205",public_code:"SANDBOX_SCHEMA_UNAVAILABLE"});
    return true;
  });
});
test("transport and parsing failures never log exception details",async()=>{
  await assert.rejects(backendFetch("auth_user","https://fixture.invalid/private",{},async()=>{throw new Error("private token");}),error=>{
    assert.deepEqual(diagnostic(error),{stage:"auth_user",reason:"network",http:null,code:null,public_code:"SANDBOX_BACKEND_UNAVAILABLE"});
    return true;
  });
  await assert.rejects(backendJson("auth_user",new Response("private body")),error=>{
    assert.equal(diagnostic(error).reason,"invalid_response");return true;
  });
  assert.equal(diagnostic(new Error("private token")).stage,"internal");
  assert.equal(diagnostic(new SandboxBackendFailure("Bearer secret","http",500,"private token")).code,null);
  assert.equal(diagnostic(new SandboxBackendFailure("server_config","missing_config")).public_code,"SANDBOX_SERVER_CONFIG");
});
test("successful responses preserve data exactly",async()=>{
  const response=await backendFetch("rest_erp_members","https://fixture.invalid",{},async()=>Response.json([{user_id:"fixture"}]));
  assert.deepEqual(await backendJson("rest_erp_members",response),[{user_id:"fixture"}]);
});
