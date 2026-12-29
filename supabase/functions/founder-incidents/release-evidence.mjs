// Owner-managed link mapping; never trust an issue payload or browser to
// choose a URL. A missing/mismatched signal is NOT a verified fix.
const root='https://api.github.com/repos/AF7xl/almaskan_erp';
const sha=/^[0-9a-f]{40}$/;
const required=['erp-validation.yml','erp-database-validation.yml','m32-customer-acceptance.yml','m35-pricing-readiness.yml'];
export async function verifiedRepairs({get,fetcher,issues,environment}){
  if(environment!=='production')return {state:'not_configured'};
  try{
    const config=JSON.parse(get('ERP_FOUNDER_RELEASE_EVIDENCE')||'null');
    if(!config)return {state:'not_configured'};
    const origin=new URL(config.origin);
    if(origin.protocol!=='https:' || origin.origin!==config.origin ||
      !/^[a-z][a-z0-9-]*(\.[a-z][a-z0-9-]*)+\.[a-z]{2,}$/.test(origin.hostname) ||
      /(?:\.pages\.dev|\.supabase\.co|\.localhost|\.internal)$/.test(origin.hostname) ||
      !sha.test(config.commit)||!Array.isArray(config.links)||config.links.length>10)throw Error('config');
    const token=get('ERP_FOUNDER_GITHUB_READ_TOKEN');
    const request=async(url,github=false)=>{
      const headers=github?{Accept:'application/vnd.github+json',...(token?{Authorization:'Bearer '+token}:{})}:{};
      const r=await fetcher(url,{headers,redirect:'error',signal:AbortSignal.timeout(8000)});
      if(!r.ok){await r.body?.cancel();throw Error('unavailable');}
      return r;
    };
    const manifest=await (await request(origin.origin+'/erp-release.json')).json();
    if(manifest.target!=='production'||manifest.commit!==config.commit||manifest.schema!==1||
      !/^[0-9a-f]{64}$/.test(manifest.files?.['main.dart.js']))throw Error('manifest');
    const r=await request(origin.origin+'/main.dart.js');
    const reader=r.body.getReader();let size=0;const parts=[];
    try{while(true){const {value,done}=await reader.read();if(done)break;
      size+=value.length;if(size>20*1024*1024)throw Error('size');parts.push(value);}}
    finally{await reader.cancel();}
    const bytes=new Uint8Array(size);let offset=0;
    for(const part of parts){bytes.set(part,offset);offset+=part.length;}
    const hash=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),x=>x.toString(16).padStart(2,'0')).join('');
    if(hash!==manifest.files['main.dart.js'])throw Error('asset');
    const runs=await Promise.all(required.map(async name=>(await (await request(root+'/actions/workflows/'+name+'/runs?branch=main&head_sha='+config.commit+'&per_page=10',true)).json()).workflow_runs?.[0]));
    if(!runs.every(run=>run?.head_sha===config.commit&&run.head_branch==='main'&&run.status==='completed'&&run.conclusion==='success'&&['push','workflow_dispatch'].includes(run.event)))throw Error('CI');
    const candidates=issues.filter(i=>i.state==='resolved');
    const verified=[];
    for(const link of config.links){
      if(typeof link.issue!=='string'||!/^\d{1,30}$/.test(link.issue)||!Number.isSafeInteger(link.pr)||link.pr<=0)throw Error('link');
      if(!candidates.some(i=>i.id===link.issue))continue;
      const pr=await (await request(root+'/pulls/'+link.pr,true)).json();
      if(pr.merged===true&&pr.base?.ref==='main'&&pr.base?.repo?.full_name?.toLowerCase()==='af7xl/almaskan_erp'&&pr.merge_commit_sha===config.commit)
        verified.push(link.issue);
    }
    return {state:'available',ids:[...new Set(verified)],commit:config.commit};
  }catch{return {state:'unavailable'};}
}
