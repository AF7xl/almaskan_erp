import test from "node:test";
import assert from "node:assert/strict";
import {createEdgeIncidentReporter,createConfiguredEdgeReporter,sandboxFailureReason} from "./edge_incident.mjs";
const dsn="https://"+"a".repeat(32)+"@o123.ingest.de.sentry.io/42";
const config={enabled:true,dsn,environment:"staging",release:"infitbooks@"+"b".repeat(40)};
function setup(overrides={},deps={}){
 const calls=[],tasks=[];
 let clock=1700000000000;
 const report=createEdgeIncidentReporter({...config,...overrides},{
  now:()=>clock,id:()=>"c".repeat(32),schedule:p=>tasks.push(p),
  fetcher:async(url,options)=>{calls.push({url,options});return new Response(null,{status:200});},...deps,
 });
 return {report,calls,tasks,advance:ms=>{clock+=ms;},flush:async()=>Promise.all(tasks)};
}
const component="wafeq-sandbox-connect";
test("opt in and a full release hash are mandatory",()=>{
 for(const settings of [{enabled:false},{enabled:"true"},{environment:"demo"},{release:"main"},{release:config.release+"\n"},{dsn:""}]){
  const x=setup(settings);assert.equal(x.report(component,"request","internal"),false);assert.equal(x.calls.length,0);
 }
 assert.equal(createConfiguredEdgeReporter(()=>{throw Error("no environment");})(component,"request","internal"),false);
});
test("rejects unapproved, redirected, and malformed ingestion origins",()=>{
 for(const wrong of [dsn.replace("https:","http:"),dsn.replace("sentry.io","sentry.io.evil.example"),dsn+"?x=1",dsn+"\n",dsn.replace("/42",":81/42"),dsn.replace("@",":secret@")]){
  const x=setup({dsn:wrong});assert.equal(x.report(component,"request","internal"),false);assert.equal(x.calls.length,0);
 }
});
test("uses fixed minimal envelope with no raw incident payload",async()=>{
 const x=setup();
 assert.equal(x.report(component,"request","schema_unavailable",{invoice:"SECRET",token:"TOKEN"}),true);
 await x.flush();
 assert.equal(x.calls.length,1);
 const {url,options}=x.calls[0];assert.equal(url,"https://o123.ingest.de.sentry.io/api/42/envelope/");
 assert.equal(options.redirect,"error");assert.equal(options.credentials,"omit");assert.equal(options.method,"POST");
 assert.deepEqual(Object.keys(options.headers),["Content-Type"]);
 const [header,item,payload,end]=options.body.split("\n");
 assert.equal(end,"");
 const h=JSON.parse(header),i=JSON.parse(item),p=JSON.parse(payload);
 assert.equal(h.dsn,dsn);assert.equal(h.event_id,p.event_id);assert.equal(i.type,"event");
 assert.equal(i.length,new TextEncoder().encode(payload).length);
 assert.equal(p.release,config.release);assert.deepEqual(p.tags,{component,operation:"request",reason:"schema_unavailable",target:"supabase_edge"});
 assert.deepEqual(p.fingerprint,["infitbooks-edge",component,"request","schema_unavailable"]);
 assert.deepEqual(p.exception.values,[{type:"BackendUnavailable",value:component+"/request/schema_unavailable"}]);
 assert.ok(!options.body.includes("SECRET"));assert.ok(!options.body.includes("TOKEN"));
 for(const field of ["request","user","contexts","extra","breadcrumbs","stacktrace"])assert.ok(!(field in p));
});
test("untrusted free text cannot become telemetry",()=>{
 const x=setup();
 assert.equal(x.report("unknown","request","internal"),false);
 assert.equal(x.report(component,"invoice 456","internal"),false);
 assert.equal(x.report(component,"request",new Error("PII")),false);
 assert.equal(x.calls.length,0);
 assert.equal(sandboxFailureReason({reason:"password=secret"}),"internal");
 assert.equal(sandboxFailureReason({public_code:"SANDBOX_SCHEMA_UNAVAILABLE",reason:"network"}),"schema_unavailable");
 assert.equal(sandboxFailureReason({public_code:"SANDBOX_SERVER_CONFIG"}),"configuration");
 assert.equal(sandboxFailureReason({reason:"timeout"}),"timeout");
});
test("duplicates are suppressed and capped by rate windows",async()=>{
 const x=setup();
 const reasons=["internal","timeout","network","schema_unavailable","configuration","upstream_unavailable","storage_unavailable","completion_unconfirmed"];
 assert.equal(x.report(component,"request",reasons[0]),true);await x.flush();
 assert.equal(x.report(component,"request",reasons[0]),false);
 for(const reason of reasons.slice(1)){assert.equal(x.report(component,"request",reason),true);await x.flush();}
 for(const reason of reasons.slice(0,2)){assert.equal(x.report(component,"webhook",reason),true);await x.flush();}
 assert.equal(x.calls.length,10);assert.equal(x.report(component,"webhook",reasons[2]),false);
 x.advance(60001);assert.equal(x.report(component,"request","internal"),true);await x.flush();
});
test("in flight sends bounded and background scheduler failure is harmless",async()=>{
 let complete;const blocked=new Promise(resolve=>{complete=resolve;});
 const x=setup({}, {fetcher:async()=>{await blocked;return new Response(null,{status:200});}});
 assert.equal(x.report(component,"request","internal"),true);
 assert.equal(x.report(component,"request","timeout"),true);
 assert.equal(x.report(component,"request","network"),false);
 complete();await x.flush();
 assert.equal(x.report(component,"request","network"),true);await x.flush();
 const y=setup({}, {schedule:()=>{throw Error("no runtime");},fetcher:async()=>{throw Error("network secret");}});
 assert.equal(y.report(component,"request","network"),true);await new Promise(resolve=>setImmediate(resolve));
});
test("rate limit pauses reporting without retry",async()=>{
 const x=setup({}, {fetcher:async()=>new Response(null,{status:429})});
 assert.equal(x.report(component,"request","internal"),true);await x.flush();
 assert.equal(x.report(component,"request","timeout"),false);
 x.advance(60001);assert.equal(x.report(component,"request","timeout"),true);await x.flush();
});
