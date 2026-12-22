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
