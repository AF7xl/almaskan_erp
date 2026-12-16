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

verify_only="--verify-only" in sys.argv[1:]
operator="--operator" in sys.argv[1:]
if set(sys.argv[1:])-{"--verify-only","--operator"}:raise SystemExit("Invalid rehearsal arguments")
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
    if operator:
        # Synthetic separate operator only, never a member of an ERP company.
        sql("insert into erp_private.saas_operators(user_id) values(:'owner'::uuid);",{"owner":user["id"]})
        token=call("/auth/v1/token?grant_type=password",public,{"email":email,"password":password})["access_token"]
        factor=call("/auth/v1/factors",public,{"factor_type":"totp","friendly_name":"Local rehearsal"},token)
        setup_secret=factor["totp"]["secret"]
        import base64,hashlib,hmac,struct,time
        raw=base64.b32decode(setup_secret+"="*((8-len(setup_secret)%8)%8),casefold=True)
        challenge=call("/auth/v1/factors/"+factor["id"]+"/challenge",public,{},token)
        digest=hmac.new(raw,struct.pack(">Q",int(time.time())//30),hashlib.sha1).digest()
        offset=digest[-1]&15
        code=str((struct.unpack(">I",digest[offset:offset+4])[0]&0x7fffffff)%1000000).zfill(6)
        verified=call("/auth/v1/factors/"+factor["id"]+"/verify",public,{"challenge_id":challenge["id"],"code":code},token)
        strong=verified["access_token"]
        assert call("/rest/v1/rpc/erp_saas_operations_overview",public,{},strong)["currency"]=="AED"
        assert call("/rest/v1/erp_company?select=id",public,None,strong,"GET")==[]
        if verify_only:
            print("M26_LOCAL_OPERATOR_MFA_REHEARSAL_PASS")
        else:
            print("LOCAL SYNTHETIC SUPER ADMIN LOGIN")
            print("Email:",email)
            print("Password:",password)
            print("Authenticator setup key:",setup_secret)
            print("Add this local test key to your authenticator, then use its six-digit code.")
            print("Keep the test credentials private; never use this key for production.")
            # Provide a second synthetic applicant to exercise the review queue.
            applicant_email="erp-applicant-"+uuid.uuid4().hex[:12]+"@example.com"
            applicant_password=secrets.token_urlsafe(24)
            call("/auth/v1/admin/users",secret,{"email":applicant_email,"password":applicant_password,"email_confirm":True})
            applicant_token=call("/auth/v1/token?grant_type=password",public,{"email":applicant_email,"password":applicant_password})["access_token"]
            assert call("/rest/v1/rpc/erp_request_registration",public,{"p_legal":"Synthetic pending company "+uuid.uuid4().hex[:6],"p_short":"Pending trial","p_name":"Synthetic applicant"},applicant_token)["state"]=="pending"
            assert call("/rest/v1/erp_company?select=id",public,None,applicant_token,"GET")==[]
            print("LOCAL PENDING APPLICANT LOGIN")
            print("Email:",applicant_email)
            print("Password:",applicant_password)
            print("Approve the pending company and start its trial before testing this applicant in the ERP.")
        sys.exit(0)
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
