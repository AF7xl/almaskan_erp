"""M22 entitlement regression. Disposable local Supabase only."""
import concurrent.futures
import json
import secrets
import subprocess
import sys
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlparse

cfg=json.load(sys.stdin)
base=cfg["API_URL"].rstrip("/")
p=urlparse(base)
if (p.scheme,p.hostname,p.port) not in (
    ("http","localhost",54321),("http","127.0.0.1",54321)
) or p.username or p.password or p.path or p.query or p.fragment:
    raise SystemExit("REFUSED: disposable local API only")
anon=cfg.get("ANON_KEY") or cfg.get("PUBLISHABLE_KEY")
service=cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
assert anon and service
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())

def call(path,token=None,data=None,method="POST",admin=False):
    key=service if admin else anon
    req=urllib.request.Request(base+path,method=method,
        data=None if data is None else json.dumps(data).encode(),
        headers={"apikey":key,"Authorization":"Bearer "+(token or key),
                 "Content-Type":"application/json","Prefer":"return=representation"})
    with opener.open(req,timeout=20) as response:
        body=response.read()
        return json.loads(body) if body else None

def denied(fn,statuses=(400,401,403,404,409)):
    try:
        fn()
    except urllib.error.HTTPError as e:
        assert e.code in statuses,e.code
        return
    raise AssertionError("Unexpected API access")

def owner(confirmed=True):
    email="ci-m21-"+uuid.uuid4().hex+"@example.com"
    password=secrets.token_urlsafe(24)
    result=call("/auth/v1/admin/users",data={"email":email,"password":password,
                                            "email_confirm":confirmed},admin=True)
    return result["id"],email,password

def login(account):
    return call("/auth/v1/token?grant_type=password",
                data={"email":account[1],"password":account[2]})["access_token"]

def sql(query,variables=None,expected=True):
    args=["docker","exec","-i","supabase_db_almaskan_erp_local",
          "psql","-X","-qAt","-U","postgres","-d","postgres","-v","ON_ERROR_STOP=1"]
    for k,v in (variables or {}).items():
        args.extend(["-v",f"{k}={v}"])
    result=subprocess.run(args,input=query,text=True,capture_output=True,timeout=30)
    assert (result.returncode==0)==expected,result.stderr
    return result.stdout.strip()

def provision(request,account,legal="CI construction",short="CI",name="Synthetic owner",expected=True):
    return sql("select erp_private.provision_erp_tenant(:'request'::uuid,:'owner'::uuid,:'legal',:'short',:'name');",
               {"request":request,"owner":account[0],"legal":legal,"short":short,"name":name},expected)


a,b=owner(),owner()
aid=int(provision(str(uuid.uuid4()),a))
bid=int(provision(str(uuid.uuid4()),b))
at,bt=login(a),login(b)
status=lambda token:call("/rest/v1/rpc/erp_my_subscription",token,{})
assert status(at)["state"]=="unsubscribed"
assert status(bt)["state"]=="unsubscribed"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
assert call("/rest/v1/rpc/erp_current_live_admin_session",at,{"p_company":aid}) is False
denied(lambda:call("/rest/v1/erp_customers",at,{"company_id":aid,"name":"Blocked"}))
denied(lambda:call("/rest/v1/rpc/erp_my_subscription",None,{}))
denied(lambda:call("/rest/v1/rpc/erp_my_subscription",at,{"p_company":bid}))
req=str(uuid.uuid4())
def trial(request,company,expected=True):
    return sql("select erp_private.start_saas_trial(:'req'::uuid,:'company'::integer);",
      {"req":request,"company":company},expected)
end=trial(req,aid)
assert trial(req,aid)==end
trial(str(uuid.uuid4()),aid,False)
assert status(at)["state"]=="trial"
assert status(at)["access_ends_before"]==end
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[{"id":aid}]
assert call("/rest/v1/rpc/erp_current_live_admin_session",at,{"p_company":aid}) is True
assert call("/rest/v1/rpc/erp_current_live_admin_session",at,{"p_company":bid}) is False
customer=call("/rest/v1/erp_customers",at,{"company_id":aid,"name":"CI subscription"})[0]
project=call("/rest/v1/erp_projects",at,{"company_id":aid,"customer_id":customer["id"],"name":"CI project"})[0]
path=f"{aid}/{project['id']}/{uuid.uuid4()}_fixture.png"
def upload(token):
    req=urllib.request.Request(base+"/storage/v1/object/erp-project-quarantine/"+path,
       method="POST",data=b"synthetic",headers={"apikey":anon,"Authorization":"Bearer "+token,
       "Content-Type":"image/png","x-upsert":"false"})
    with opener.open(req,timeout=20) as r: return r.status
# Existing quarantine acceptance ran earlier; a trial member may upload.
assert upload(at) in (200,201)
# Expire trial in the disposable test DB; server evaluates trusted Dubai date.
sql("update erp_private.saas_trials set starts_on=(now() at time zone 'Asia/Dubai')::date-14, ends_before=(now() at time zone 'Asia/Dubai')::date where company_id=:'company'::integer;",{"company":aid})
assert status(at)["state"]=="expired"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
assert call("/rest/v1/erp_customers?id=eq."+customer["id"],at,method="GET")==[]
assert call("/rest/v1/rpc/erp_current_live_admin_session",at,{"p_company":aid}) is False
path=f"{aid}/{project['id']}/{uuid.uuid4()}_expired.png"
denied(lambda:upload(at))
denied(lambda:call("/rest/v1/erp_customers",at,{"company_id":aid,"name":"Expired write"}))
def paid(company,days):
    sql("select erp_private.record_saas_paid_month(gen_random_uuid(),:'company'::integer,gen_random_uuid()::text,39900,((now() at time zone 'Asia/Dubai')::date+:'days'::integer));",{"company":company,"days":days})
paid(aid,-32)
assert status(at)["state"]=="grace"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[{"id":aid}]
paid(aid,0)
assert status(at)["state"]=="active"
assert call("/rest/v1/erp_customers?id=eq."+customer["id"],at,method="GET")[0]["id"]==customer["id"]
assert status(bt)["state"]=="unsubscribed"
assert call("/rest/v1/erp_company?select=id",bt,method="GET")==[]
# Legacy internal tenants retain prior access. Billing status reveals nothing.
legacy=owner()
call("/rest/v1/erp_members",data={"user_id":legacy[0],"company_id":1,"display_name":"CI legacy","role":"admin"},admin=True)
call("/rest/v1/erp_company_access",data={"user_id":legacy[0],"company_id":1},admin=True)
lt=login(legacy)
assert status(lt) is None
assert call("/rest/v1/erp_company?select=id",lt,method="GET")==[{"id":1}]
# Billing exceptions are append-only operator review holds, not refunds.
hold_req=str(uuid.uuid4())
def hold(request,company,revision,held,reason,reference,expected=True):
    return sql("select erp_private.set_saas_billing_hold(:'request'::uuid,:'company'::integer,:'revision'::integer,:'held'::boolean,:'reason',:'reference');",
        {"request":request,"company":company,"revision":revision,"held":str(held).lower(),"reason":reason,"reference":reference},expected)
assert hold(hold_req,aid,0,True,"dispute_review","synthetic-case")=="1"
assert status(at)["state"]=="billing_review"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
assert call("/rest/v1/rpc/erp_current_live_admin_session",at,{"p_company":aid}) is False
denied(lambda:call("/rest/v1/erp_customers",at,{"company_id":aid,"name":"Held write"}))
assert hold(hold_req,aid,0,True,"dispute_review","synthetic-case")=="1"
hold(hold_req,bid,0,True,"dispute_review","synthetic-case",False)
hold(str(uuid.uuid4()),aid,0,False,"review_resolved","synthetic-case",False)
denied(lambda:call("/rest/v1/rpc/set_saas_billing_hold",at,{"p_request":str(uuid.uuid4()),"p_company":aid,"p_expected_revision":1,"p_held":False,"p_reason":"review_resolved","p_reference":"forbidden"}))
assert hold(str(uuid.uuid4()),aid,1,False,"review_resolved","synthetic-case")=="2"
assert status(at)["state"]=="active"
assert call("/rest/v1/erp_customers?id=eq."+customer["id"],at,method="GET")[0]["id"]==customer["id"]
assert hold(hold_req,aid,0,True,"dispute_review","synthetic-case")=="1"
assert status(at)["state"]=="active"
assert status(bt)["state"]=="unsubscribed"
assert status(lt) is None
print("M22_BILLING_HOLD_REPLAY_ISOLATION_PASS")
call("/auth/v1/logout?scope=local",at)
assert status(at) is None
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
print("M22_TRIAL_EXPIRY_GRACE_RENEWAL_SESSION_ISOLATION_PASS")
