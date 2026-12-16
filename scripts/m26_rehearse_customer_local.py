"""Create a new synthetic managed trial tenant on the dedicated LOCAL stack.
Never use this as a hosted onboarding or payment operation.
Prints newly generated test login ONLY to a local interactive developer.
"""
import json
import os
import secrets
import subprocess
import sys
import urllib.request
import uuid
from urllib.parse import urlsplit

verify_only=sys.argv[1:]==["--verify-only"]
if sys.argv[1:] and not verify_only:raise SystemExit("Invalid rehearsal arguments")
if (os.getenv("CI") or os.getenv("GITHUB_ACTIONS")) and not verify_only:
    raise SystemExit("No credential output in CI")
cfg=json.load(sys.stdin)
base=cfg["API_URL"].rstrip("/")
u=urlsplit(base)
if (u.scheme,u.hostname,u.port) not in {("http","localhost",54321),("http","127.0.0.1",54321)} or u.username or u.password or u.path or u.query or u.fragment:
    raise SystemExit("Refused: local ERP API required")
secret=cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
public=cfg.get("ANON_KEY") or cfg.get("PUBLISHABLE_KEY")
if not secret or not public:
    raise SystemExit("Local stack keys unavailable")
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):return None
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
def sql(query,params=None):
    args=["docker","exec","-i","supabase_db_almaskan_erp_local","psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"]
    for k,v in (params or {}).items():
        args.extend(["-v",k+"="+v])
    r=subprocess.run(args,input=query,text=True,capture_output=True,timeout=30)
    if r.returncode:raise RuntimeError("Local database operation failed; inspect local setup")
    return r.stdout.strip()
# Ensure the specific local container and required schema exist before creating Auth identity.
assert sql("select (to_regprocedure('erp_private.provision_erp_tenant(uuid,uuid,text,text,text)') is not null and to_regprocedure('erp_private.start_saas_trial(uuid,integer)') is not null)::int;")=="1"
def call(path,key,body,token=None,method="POST"):
    req=urllib.request.Request(base+path,method=method,
        data=None if body is None else json.dumps(body).encode(),
        headers={"apikey":key,"Authorization":"Bearer "+(token or key),"Content-Type":"application/json"})
    with opener.open(req,timeout=20) as r:return json.loads(r.read())
email="erp-rehearsal-"+uuid.uuid4().hex[:12]+"@example.com"
password=secrets.token_urlsafe(24)
try:
    user=call("/auth/v1/admin/users",secret,{"email":email,"password":password,"email_confirm":True})
    company=sql("""begin;
select erp_private.provision_erp_tenant(:'request'::uuid,:'owner'::uuid,'Synthetic rehearsal company','Trial company','Synthetic owner') as company \\gset
select erp_private.start_saas_trial(:'trial'::uuid,:'company'::integer) as trial_end \\gset
select :'company';
commit;
""",{"request":str(uuid.uuid4()),"owner":user["id"],"trial":str(uuid.uuid4())})
    assert company.isdigit() and int(company)>2
    token=call("/auth/v1/token?grant_type=password",public,{"email":email,"password":password})["access_token"]
    entitlement=call("/rest/v1/rpc/erp_my_subscription",public,{},token)
    companies=call("/rest/v1/erp_company?select=id",public,None,token,"GET")
    assert entitlement["state"]=="trial" and companies==[{"id":int(company)}]
except Exception:
    raise SystemExit("Local trial provisioning not confirmed. Do not use any partially created identity.")
# Developer shell only. No secrets, service keys or business data persisted.
if verify_only:
    print("M26_LOCAL_FULL_ERP_TRIAL_REHEARSAL_PASS")
else:
    print("LOCAL SYNTHETIC CUSTOMER LOGIN")
    print("Email:",email)
    print("Password:",password)
    print("Company:",company)
    print("Trial verified; only this synthetic company is accessible.")
