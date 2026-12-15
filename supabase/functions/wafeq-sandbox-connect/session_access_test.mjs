import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";

// Evaluate only the production helper with a synthetic fetch and environment.
// No network, provider credentials, OAuth callback or live accounting action.
const source=readFileSync(new URL("./index.ts",import.meta.url),"utf8");
const start=source.indexOf("async function requestAccess(req:Request,company:number){");
const end=source.indexOf("async function caller(req:Request){",start);
assert.ok(start>=0&&end>start);
const helper=source.slice(start,end).replace("req:Request,company:number","req,company");
function fixture(fetch, key="fixture-public-key"){
  return vm.runInNewContext(helper+"\nrequestAccess",{
    Deno:{env:{get:(name)=>name==="SUPABASE_ANON_KEY"?key:undefined}},
    base:"https://fixture.invalid",
    fetch,AbortSignal,
  });
}
const req=new Request("https://fixture.invalid",{headers:{Authorization:"Bearer fixture-user-token"}});
test("sandbox entry checks actual caller token and exact company against live session RPC",async()=>{
  let calls=0;
  const gate=fixture(async(url,opts)=>{
    calls++;
    assert.equal(url,"https://fixture.invalid/rest/v1/rpc/erp_current_live_admin_session");
    assert.equal(opts.headers.Authorization,"Bearer fixture-user-token");
    assert.equal(opts.headers.apikey,"fixture-public-key");
    assert.equal(opts.redirect,"error");
    assert.equal(JSON.parse(opts.body).p_company,3);
    return Response.json(true);
  });
  assert.equal(await gate(req,3),true);
  assert.equal(calls,1);
  for(const bad of [0,-1,1.5,1000000000,"3",null])assert.equal(await gate(req,bad),false);
  assert.equal(await gate(new Request("https://fixture.invalid"),3),false);
  assert.equal(calls,1);
});
test("sandbox session check fails closed for revoked access, malformed RPC or outage",async()=>{
  for(const response of [Response.json(false),Response.json({allowed:true}),Response.json(true,{status:403}),new Response("invalid")]){
    assert.equal(await fixture(async()=>response)(req,3),false);
  }
  assert.equal(await fixture(async()=>{throw Error("fixture unavailable")})(req,3),false);
  assert.equal(await fixture(async()=>{throw Error("unexpected call")},"")(req,3),false);
});
test("request dispatch has the session check before all user-initiated actions",()=>{
  const dispatch=source.slice(source.indexOf("Deno.serve(async(req:Request)=>{"));
  const gate=dispatch.indexOf("if(!await requestAccess(req,company)||!await activeAccess(user,company))");
  const first=dispatch.indexOf('if(data.action==="list_local_drafts")');
  assert.ok(gate>0&&first>gate);
});
