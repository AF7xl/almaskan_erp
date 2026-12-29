"""Optional sanitized CI event transport; disabled unless founder opts in."""
import hashlib
import json
import re
import urllib.request
from datetime import datetime, timezone

from m24_ci_triage import WORKFLOWS, JOBS, STEPS

PROJECT = '4512626756288592'
DSN_PATTERN = re.compile(r'https://[a-f0-9]{32}@o[0-9]+\.ingest\.de\.sentry\.io/'+PROJECT)


def envelope(report, dsn):
    if not DSN_PATTERN.fullmatch(dsn):
        raise ValueError('Unexpected Sentry project/region')
    run, attempt, sha = report['run_id'], report['attempt'], report['commit']
    workflow = report['workflow']
    if (type(run) is not int or run < 1 or type(attempt) is not int or attempt < 1
        or not re.fullmatch(r'[0-9a-f]{40}',sha) or workflow not in WORKFLOWS.values()):
        raise ValueError('Invalid QA report identity')
    allowed_jobs = set(JOBS.values()) | {'unknown','other_job'}
    allowed_checks = set(STEPS.values()) | {'other_step','job_failed','inspect_workflow'}
    findings = report['findings']
    if not isinstance(findings,list) or not 1 <= len(findings) <= 100:
        raise ValueError('Invalid QA findings')
    categories = []
    for item in findings:
        job, check = item['job'],item['check']
        if job not in allowed_jobs or check not in allowed_checks:
            raise ValueError('Unrecognized QA category')
        categories.append(job+':'+check)
    categories = sorted(set(categories))
    eid = hashlib.sha256(f'infitbooks-ci:{run}:{attempt}'.encode()).hexdigest()[:32]
    data = {
        'event_id':eid,'timestamp':datetime.now(timezone.utc).isoformat(),
        'platform':'other','level':'error','environment':'qa',
        'release':'infitbooks@'+sha,
        'message':'Synthetic CI regression: '+workflow,
        'fingerprint':['infitbooks-ci',workflow,*categories],
        'tags':{'origin':'synthetic_ci','qa_workflow':workflow},
        'extra':{'failed_checks':categories,'github_run_id':run,'run_attempt':attempt,
                 'source_note':'Synthetic test failure only. Inspect linked GitHub run; no customer incident or runtime stack is implied.'}
    }
    payload = json.dumps(data,separators=(',',':')).encode()
    header = json.dumps({'event_id':eid,'dsn':dsn},separators=(',',':')).encode()
    item = json.dumps({'type':'event','length':len(payload)},separators=(',',':')).encode()
    return header+b'\n'+item+b'\n'+payload+b'\n'


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None


def send(report, dsn):
    body = envelope(report,dsn)
    host = dsn.split('@',1)[1].split('/',1)[0]
    request = urllib.request.Request(f'https://{host}/api/{PROJECT}/envelope/',
          data=body,headers={'Content-Type':'application/x-sentry-envelope'},method='POST')
    opener = urllib.request.build_opener(NoRedirect())
    with opener.open(request,timeout=15) as response:
        if not 200 <= response.status < 300:
            raise ValueError('Sentry intake not accepted')
    # No DSN, raw response, exception context, or customer data is logged.
