import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";
import {resolveSandboxCallback} from "./sandbox_callback.mjs";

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

test("sandbox callback accepts only the dedicated local callback or a hosted HTTPS origin",()=>{
  const local="http://localhost:54321/functions/v1/wafeq-sandbox-connect";
  assert.deepEqual(resolveSandboxCallback("http://kong:8000",local),{url:local,kind:"local"});
  assert.deepEqual(resolveSandboxCallback("http://127.0.0.1:54321",local),{url:local,kind:"local"});
  assert.equal(resolveSandboxCallback("http://kong:8000"),null);
  for(const bad of ["http://localhost:54321/functions/v1/wafeq-live-connect","http://localhost:54321/functions/v1/wafeq-sandbox-connect?x=1","https://example.com/callback","http://evil.invalid/callback"])assert.equal(resolveSandboxCallback("http://kong:8000",bad),null);
  assert.deepEqual(resolveSandboxCallback("https://fixture.supabase.co"),{url:"https://fixture.supabase.co/functions/v1/wafeq-sandbox-connect",kind:"hosted"});
  assert.equal(resolveSandboxCallback("https://fixture.supabase.co",local),null);
  for(const bad of ["http://example.com","https://user:pass@fixture.supabase.co","https://fixture.supabase.co/path","https://fixture.supabase.co?x=1"])assert.equal(resolveSandboxCallback(bad),null);
});
test("sandbox status adds configuration booleans without exposing secrets",()=>{
  const start=source.indexOf('if(data.action==="status"){');
  const end=source.indexOf('if(data.action===',start+1);
  assert.ok(start>=0&&end>start);
  const status=source.slice(start,end);
  assert.match(status,/return json\(\{environment:"sandbox",configured,\.\.\.access/);
  assert.match(status,/environment:"sandbox"/);
  assert.match(status,/callback_ready:callbackConfig!==null/);
  assert.match(status,/api_key_ready:sandboxKey\(\)!==null/);
  assert.doesNotMatch(status,/api_key:\s*|client_secret:\s*|client_id:\s*|service_role:\s*/);
});


test("approval timing is limited to active requests and never includes credentials or user IDs",()=>{
  const functions=[
    source.slice(source.indexOf("function stateOf("),source.indexOf("async function finish(")),
    source.slice(source.indexOf("function upgradeState("),source.indexOf("const clearUpgrade=")),
  ].join("\n").replaceAll(":Row|undefined","").replaceAll(":string","").replaceAll(":boolean","");
  const server="2030-01-01T00:00:00.000Z",later="2030-01-01T00:10:00.000Z";
  const window=vm.runInNewContext(functions+"\npendingWindow",{
    now:()=>server,Date:{parse:Date.parse,now:()=>Date.parse(server)},
  });
  const row={status:"pending",initiator:"alice",expires_at:later,state_hash:"hidden",pkce_verifier:"hidden"};
  const read=(data,user="alice")=>({...window(data,user)});
  assert.deepEqual(read(row),{own_attempt:true,server_time:server,authorization_expires_at:later});
  assert.equal(read(row,"bob").own_attempt,false);
  assert.deepEqual(read({...row,expires_at:server}),{});
  assert.deepEqual(read({...row,status:"authorized"}),{});
  assert.deepEqual(read({...row,status:"failed"}),{});
  const upgrade={...row,status:"authorized",expires_at:server,upgrade_status:"pending",upgrade_expires_at:later,upgrade_initiator:"bob"};
  assert.deepEqual(read(upgrade),{own_attempt:false,server_time:server,authorization_expires_at:later});
  assert.equal(read(upgrade,"bob").own_attempt,true);
  assert.deepEqual(read({...upgrade,upgrade_expires_at:server}),{});
});
