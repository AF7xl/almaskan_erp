import test from 'node:test';
import assert from 'node:assert/strict';
import {summarizeIssues,createIncidentHandler} from './feed.mjs';
const issue = (extra={}) => ({id:'1',project:{id:'4512626756288592'},shortId:'INFITBOOKS-3',
  status:'unresolved',count:'7',metadata:{type:'InvalidState',value:'invoiceSave'},
  title:'PRIVATE CUSTOMER',...extra});
test('only sanitized fields; provider resolution does not imply verified deployment',()=>{
  const row=summarizeIssues([issue({status:'resolved'})])[0];
  assert.equal(row.state,'resolved');assert.equal(row.repair,'not_applicable');
  assert.equal(row.occurrences,7);assert.equal(row.operation,'invoiceSave');
  assert.ok(!JSON.stringify(row).includes('PRIVATE'));
  assert.throws(()=>summarizeIssues([issue({project:{id:'2'}})]));
  assert.throws(()=>summarizeIssues([issue(),issue()]));
});
test('explicit repair statuses and unknown data',()=>{
  assert.equal(summarizeIssues([issue({derivedData:{hasOpenFixPr:true}})])[0].repair,'proposed');
  assert.equal(summarizeIssues([issue({derivedData:{blocker:'blocked',hasOpenFixPr:true}})])[0].repair,'blocked');
  assert.equal(summarizeIssues([issue({derivedData:{progress:'fix_applied'}})])[0].repair,'reported');
  assert.equal(summarizeIssues([issue({count:'bad',metadata:{value:'PII'}})])[0].occurrences,null);
});
const request=()=>new Request('https://example.test',{method:'POST',headers:{Authorization:'Bearer a.b.c'},body:JSON.stringify({environment:'staging'})});
const env=key=>({SUPABASE_URL:'https://db.example',SUPABASE_ANON_KEY:'public',ERP_FOUNDER_SENTRY_READ_TOKEN:'private'}[key]);
test('denied caller never accesses provider',async()=>{
  let calls=0;
  const handle=createIncidentHandler({get:env,fetcher:async()=>{calls++;return Response.json(null);}});
  assert.equal((await handle(request())).status,403); assert.equal(calls,1);
});
test('authorized request scopes provider query and never returns secret',async()=>{
  let calls=0;
  const handle=createIncidentHandler({get:env,fetcher:async(url,opt)=>{
    calls++;
    if(calls===1){assert.equal(opt.headers.Authorization,'Bearer a.b.c');return Response.json({summary:{},companies:[]});}
    assert.equal(url.hostname,'de.sentry.io');assert.equal(url.searchParams.get('environment'),'staging');
    assert.equal(url.searchParams.get('project'),'4512626756288592');
    assert.equal(opt.headers.Authorization,'Bearer private');return Response.json([issue()]);
  }});
  const result=await handle(request()); assert.equal(result.status,200);
  const body=await result.json();assert.equal(body.issues.length,1);assert.ok(!JSON.stringify(body).includes('private'));
});
test('missing token is explicit and does not contact provider',async()=>{
  const handle=createIncidentHandler({get:k=>k==='ERP_FOUNDER_SENTRY_READ_TOKEN'?undefined:env(k),
    fetcher:async()=>Response.json({summary:{},companies:[]})});
  assert.deepEqual(await (await handle(request())).json(),{state:'not_configured'});
});

test('production evidence must match deployed asset, CI and merged repair',async()=>{
  const {verifiedRepairs}=await import('./release-evidence.mjs');
  const {createHash,webcrypto}=await import('node:crypto');
  if(!globalThis.crypto)globalThis.crypto=webcrypto;
  const commit='a'.repeat(40), asset='synthetic asset';
  const hash=createHash('sha256').update(asset).digest('hex');
  const config={origin:'https://app.infitbooks.example',commit,links:[{issue:'1',pr:2}]};
  const get=k=>k==='ERP_FOUNDER_RELEASE_EVIDENCE'?JSON.stringify(config):undefined;
  let invalid=false,calls=0;
  const fetcher=async(url)=>{
    calls++;
    if(url.endsWith('/erp-release.json'))return Response.json({schema:1,target:'production',commit,files:{'main.dart.js':hash}});
    if(url.endsWith('/main.dart.js'))return new Response(invalid?'wrong asset':asset);
    if(url.includes('/actions/workflows/'))return Response.json({workflow_runs:[{head_sha:commit,head_branch:'main',status:'completed',conclusion:'success',event:'push'}]});
    if(url.endsWith('/pulls/2'))return Response.json({merged:true,base:{ref:'main',repo:{full_name:'AF7xl/almaskan_erp'}},merge_commit_sha:commit});
    throw Error('Unexpected URL');
  };
  const args={get,fetcher,issues:[{id:'1',state:'resolved'}],environment:'production'};
  assert.deepEqual(await verifiedRepairs({...args,environment:'staging'}),{state:'not_configured'});
  assert.equal(calls,0);
  assert.deepEqual(await verifiedRepairs(args),{state:'available',ids:['1'],commit});
  invalid=true;
  assert.deepEqual(await verifiedRepairs(args),{state:'unavailable'});
});
