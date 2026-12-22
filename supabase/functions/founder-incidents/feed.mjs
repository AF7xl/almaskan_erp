import {verifiedRepairs} from './release-evidence.mjs';
// Allowlisted, read-only summaries. Never return Sentry titles, messages,
// stack traces, user identities, raw payloads, or provider credentials.
const environments = new Set(['production','staging','local','internal']);
const operations = new Set(['startup','configuration','framework','platform','asynchronous',
  'invoiceLoad','invoiceEditor','invoiceSave','invoiceExport','quoteLoad','quoteEditor',
  'quoteSave','quoteExport','expenseLoad','expenseSave','paymentLoad','paymentSave',
  'reportLoad','reportExport','designLoad','designPreview','designSave','fileUpload',
  'documentIssue','settingsLoad','settingsSave','recordLoad','recordSave','sandboxRequest',
  'liveRequest','connectivityTest','recoveryExercise','repairExercise']);
const categories = new Set(['Timeout','InvalidFormat','InvalidState','InvalidArgument',
  'FlutterError','Assertion','TypeError','RuntimeError','OperationError','BackendUnavailable']);
const iso = value => typeof value === 'string' && /^\d{4}-\d\d-\d\dT/.test(value) &&
  Number.isFinite(Date.parse(value)) ? new Date(value).toISOString() : null;
const count = value => {
  const text = String(value ?? '');
  if (!/^\d{1,15}$/.test(text)) return null;
  return Number(text);
};

export function summarizeIssues(raw) {
  if (!Array.isArray(raw)) throw Error('Invalid issue feed');
  const seen = new Set();
  return raw.map(item => {
    const id = String(item?.id ?? '');
    if (!/^\d{1,30}$/.test(id) || seen.has(id) ||
      String(item?.project?.id) !== '4512626756288592') throw Error('Unexpected issue identity');
    seen.add(id);
    const d = item.derivedData;
    const state = item.status === 'resolved' ? 'resolved' :
      item.status === 'ignored' || item.status === 'archived' ? 'archived' :
      item.status === 'unresolved' ? 'open' : 'unknown';
    const blocker = typeof d?.blocker === 'string' && d.blocker !== 'none' &&
      d.blocker !== 'unknown' && d.blocker !== '';
    const repair = state !== 'open' ? 'not_applicable' : blocker ? 'blocked' :
      d?.hasOpenFixPr === true ? 'proposed' : d?.progress === 'fix_applied' ? 'reported' :
      d?.hasRootCause === true ? 'investigated' : 'not_confirmed';
    const operation = item.metadata?.value;
    const type = item.metadata?.type;
    return {id, reference: /^INFITBOOKS-\d+$/.test(item.shortId) ? item.shortId : 'Issue '+id,
      state, repair,
      operation: operations.has(operation) ? operation : null,
      category: categories.has(type) ? type : null,
      priority: ['high','medium','low'].includes(item.priority) ? item.priority : 'unknown',
      occurrences: count(item.count), first_seen: iso(item.firstSeen), last_seen: iso(item.lastSeen)};
  });
}

const headers = {'Content-Type':'application/json','Cache-Control':'no-store',
  'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info',
  'Access-Control-Allow-Methods':'POST,OPTIONS'};
const reply = (status, data) => new Response(JSON.stringify(data), {status,headers});

export function createIncidentHandler({get, fetcher = fetch}) {
  return async request => {
    if (request.method === 'OPTIONS') return new Response(null,{status:204,headers});
    if (request.method !== 'POST') return reply(405,{error:'Unsupported request'});
    const authorization = request.headers.get('Authorization') ?? '';
    if (!/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(authorization)) return reply(401,{error:'Sign in required'});
    try {
      // Existing RPC enforces approved administrator access and MFA against
      // the authenticated user's JWT. No privileged service key is used.
      const base = get('SUPABASE_URL'), key = get('SUPABASE_ANON_KEY');
      if (!base || !key) return reply(503,{error:'Authorization unavailable'});
      const auth = await fetcher(base+'/rest/v1/rpc/erp_saas_operations_overview',{
        method:'POST',headers:{Authorization:authorization,apikey:key,'Content-Type':'application/json'},
        body:'{}',redirect:'error',signal:AbortSignal.timeout(5000)});
      if (!auth.ok) { await auth.body?.cancel(); return reply(403,{error:'Administrator access required'}); }
      const overview = await auth.json();
      if (!overview || typeof overview.summary !== 'object' || overview.summary === null ||
        !Array.isArray(overview.companies)) return reply(403,{error:'Administrator access required'});
      if (Number(request.headers.get('Content-Length') ?? '0') > 1024) return reply(400,{error:'Invalid request'});
      const input = await request.json();
      if (!environments.has(input?.environment)) return reply(400,{error:'Invalid environment'});
      const token = get('ERP_FOUNDER_SENTRY_READ_TOKEN');
      if (!token) return reply(200,{state:'not_configured'});
      const url = new URL('https://de.sentry.io/api/0/organizations/infitbooks/issues/');
      url.search = new URLSearchParams({project:'4512626756288592',environment:input.environment,
        query:'issue.category:error',statsPeriod:'14d',sort:'date',limit:'100'}).toString();
      const result = await fetcher(url,{headers:{Authorization:'Bearer '+token,Accept:'application/json'},
        redirect:'error',signal:AbortSignal.timeout(8000)});
      if (!result.ok) { await result.body?.cancel(); return reply(503,{error:'Monitoring unavailable'}); }
      const raw = await result.json();
      const issues = summarizeIssues(raw);
      // Always label results as a limited snapshot; no claim of exhaustive history.
      return reply(200,{state:'available',environment:input.environment,period:'14d',
        fetched_at:new Date().toISOString(),issues,verification:await verifiedRepairs({get,fetcher,issues,environment:input.environment})});
    } catch { return reply(503,{error:'Monitoring unavailable'}); }
  };
}
