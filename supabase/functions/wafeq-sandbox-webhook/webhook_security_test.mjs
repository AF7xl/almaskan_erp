import test from "node:test";
import assert from "node:assert/strict";
import {createHmac,webcrypto} from "node:crypto";
import {verifyWebhook,parseSandboxEvent} from "./webhook_security.mjs";
if(!globalThis.crypto)globalThis.crypto=webcrypto;
const key=Buffer.alloc(32,42),secret="whsec_"+key.toString("base64"),now=1800000000,id="evt_example";
const sample={id,type:"document.status",version:"1",environment:"sandbox",test:false,created_at:"2026-12-14T10:00:00Z",participant_id:"0235:1990000001",data:{document_id:"inv_example",source_id:"fa8792d3-8a28-4e9c-8fdb-8e1ead59b821",taxpayer_id:"txpay_example",grant_ids:["tgr_example"],delivery_status:"forwarded"}};
const raw=new TextEncoder().encode(JSON.stringify(sample));
function signed(body=raw,t=now,ident=id){
  const s=createHmac("sha256",key).update(ident+"."+t+".").update(body).digest("base64");
  return new Headers({"webhook-id":ident,"webhook-timestamp":String(t),"webhook-signature":"v1,"+s});
}
test("raw body HMAC, timestamp and rotation are checked",async()=>{
  assert.equal(await verifyWebhook(raw,signed(),[secret],now),true);
  assert.equal(await verifyWebhook(raw,signed(),["whsec_"+Buffer.alloc(32,7).toString("base64"),secret],now),true);
  assert.equal(await verifyWebhook(new TextEncoder().encode(JSON.stringify(sample,null,2)),signed(),[secret],now),false);
  assert.equal(await verifyWebhook(raw,signed(raw,now-301),[secret],now),false);
  assert.equal(await verifyWebhook(raw,signed(raw,now+301),[secret],now),false);
  assert.equal(await verifyWebhook(raw,signed(),["whsec_"+Buffer.alloc(32,7).toString("base64")],now),false);
});
test("only scoped sandbox document hints are accepted; portal tests never bind a source",()=>{
  const parsed=parseSandboxEvent(sample,id);
  assert.equal(parsed.fields.status_hint,"forwarded");assert.equal(parsed.source_id,sample.data.source_id);
  assert.equal(parseSandboxEvent({...sample,environment:"live"},id),null);
  assert.equal(parseSandboxEvent(sample,"evt_other"),null);
  assert.equal(parseSandboxEvent({...sample,type:"document.reported"},id).ignored,true);
  assert.equal(parseSandboxEvent({...sample,data:{...sample.data,grant_ids:[]}},id).ignored,true);
  assert.equal(parseSandboxEvent({...sample,test:true},id).source_id,undefined);
});
