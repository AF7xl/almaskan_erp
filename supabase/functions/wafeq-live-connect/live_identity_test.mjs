import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {validLiveKey,expectedTin,readLiveAuthorization,allowedScopedRpc,boundedProviderJson} from "./live_identity.mjs";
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

test("explicit outgoing consent requires exact read/write/taxpayer scopes and excludes inbound",()=>{
 const outgoing={...attempt,requested_mode:"outgoing"};
 assert.equal(readLiveAuthorization(token,outgoing),null);
 const authorized={...token,scope:"taxpayer:read invoices:write invoices:read"};
 assert.deepEqual(readLiveAuthorization(authorized,outgoing),{taxpayer_id:"txpay_demo",grant_id:"tgr_demo",tin:"1990000001"});
 assert.equal(readLiveAuthorization({...authorized,scope:authorized.scope+" inbound:read"},outgoing),null);
 assert.equal(readLiveAuthorization(authorized,{...outgoing,requested_mode:"unknown"}),null);
});

test("incoming consent requires exact read/inbound scopes and excludes outgoing write",()=>{
 const a={...attempt,requested_mode:"incoming"};
 assert.equal(readLiveAuthorization(token,a),null);
 const t={...token,scope:"taxpayer:read inbound:read invoices:read"};
 assert.ok(readLiveAuthorization(t,a));
 assert.equal(readLiveAuthorization({...t,scope:t.scope+" invoices:write"},a),null);
});

test("M17 scoped RPC policies deny cross-company, forged user, unknown RPC and unexpected flag arguments",()=>{
 const user="00000000-0000-4000-8000-000000000001",other="00000000-0000-4000-8000-000000000002",args={p_company:1,p_user:user};
 assert.equal(allowedScopedRpc("outgoing","erp_live_claim_submission",args,1,user),true);
 assert.equal(allowedScopedRpc("credit","erp_credit_claim",args,1,user),true);
 assert.equal(allowedScopedRpc("supplier","erp_record_supplier_payment",args,1,user),true);
 assert.equal(allowedScopedRpc("supplier","erp_list_supplier_payables",args,1,user),false);
 assert.equal(allowedScopedRpc("inbound","erp_incoming_ingest_xml",args,1,user),true);
 for(const bad of [{p_company:2,p_user:user},{p_company:1,p_user:other},{p_company:"1",p_user:user},{p_company:1},null,[],Object.create(args)])assert.equal(allowedScopedRpc("outgoing","erp_live_claim_submission",bad,1,user),false);
 assert.equal(allowedScopedRpc("credit","erp_live_claim_submission",args,1,user),false);
 assert.equal(allowedScopedRpc("outgoing","erp_live_independent_review",args,1,user),false);
 assert.equal(allowedScopedRpc("outgoing","constructor",args,1,user),false);
 assert.equal(allowedScopedRpc("__proto__","constructor",args,1,user),false);
 assert.equal(allowedScopedRpc("outgoing","erp_live_submission_release_enabled",{},1,user),true);
 assert.equal(allowedScopedRpc("outgoing","erp_live_submission_release_enabled",args,1,user),false);
 assert.equal(allowedScopedRpc("outgoing","erp_live_finish_submission",{p_company:1},1,user),true);
 assert.equal(allowedScopedRpc("outgoing","erp_live_finish_submission",args,1,user),false);
 assert.equal(allowedScopedRpc("credit","erp_credit_mark_uncertain",{p_company:2},1,user),false);
 assert.equal(allowedScopedRpc("outgoing","erp_live_claim_submission",args,1,"invalid"),false);
});

test("M17 provider JSON parser bounds bytes and cancels oversized streaming bodies",async()=>{
 const valid=JSON.stringify({name:"شركة",status:"queued"});
 assert.deepEqual(await boundedProviderJson(new Response(valid),new TextEncoder().encode(valid).length),JSON.parse(valid));
 await assert.rejects(boundedProviderJson(new Response(valid),valid.length));
 await assert.rejects(boundedProviderJson(new Response("{}",{headers:{"content-length":"999"}}),32));
 await assert.rejects(boundedProviderJson(new Response('{"status":'),32));
 await assert.rejects(boundedProviderJson(new Response(new Uint8Array([0x22,0xff,0x22])),32));
 await assert.rejects(boundedProviderJson(new Response(null),32));
 let cancelled=false;
 const stream=new ReadableStream({start(controller){controller.enqueue(new Uint8Array(10));controller.enqueue(new Uint8Array(10));},cancel(){cancelled=true;}});
 await assert.rejects(boundedProviderJson(new Response(stream),16));
 assert.equal(cancelled,true);
});

test("live setup status cannot act as an invoice authorization",()=>{
 const source=readFileSync(new URL("./index.ts",import.meta.url),"utf8");
 const start=source.indexOf('if(d.action==="status"){');
 const end=source.indexOf('if(!configured)return json({error:"Live setup disabled"}',start);
 assert.ok(start>0&&end>start);
 const status=source.slice(start,end);
 assert.match(status,/let submissionReleaseEnabled=false/);
 assert.match(status,/outgoingConfigured&&Deno.env.get\("WAFEQ_LIVE_SUBMISSION_ENABLED"\)==="true"/);
 assert.match(status,/erp_live_submission_release_enabled/);
 assert.match(status,/release.json\(\)===true/);
 assert.match(status,/if\(!await requestAccess\(req,user,company\)\)/);
 assert.match(status,/environment:"live"/);
 assert.doesNotMatch(status,/prepare_submission|confirm_submission|send_enabled:true|client_secret:\s*|api_key:\s*/);
 assert.match(source,/Response.json\(\{\.\.\.body,send_enabled:false\}/);
});
