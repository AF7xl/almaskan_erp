"""M21 onboarding regression. Disposable local Supabase only."""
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

signature="erp_private.provision_erp_tenant(uuid,uuid,text,text,text)"
assert sql("select count(*) from unnest(array['anon','authenticated','service_role']) r where has_function_privilege(r,'"+signature+"','EXECUTE');")=="0"
assert sql("select count(*) from unnest(array['anon','authenticated','service_role']) r where has_table_privilege(r,'erp_private.tenant_onboarding_requests','SELECT,INSERT,UPDATE,DELETE');")=="0"
a,b=owner(),owner()
a_token,b_token=login(a),login(b)
assert call("/rest/v1/erp_company?select=id",a_token,method="GET")==[]
# Clients cannot use even a correctly shaped provisioning request.
denied(lambda:call("/rest/v1/rpc/provision_erp_tenant",a_token,
    {"p_request":str(uuid.uuid4()),"p_owner":a[0],"p_legal":"Forbidden",
     "p_short":"Forbidden","p_owner_name":"Forbidden"}))
denied(lambda:call("/rest/v1/erp_company",a_token,{"id":999999998,"legal_name":"Forbidden","short_name":"Forbidden"}))
before=int(sql("select count(*) from public.erp_company;"))
req_a,req_b=str(uuid.uuid4()),str(uuid.uuid4())
# Two concurrent retries and one distinct onboarding must allocate exactly two companies.
with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
    futures=[pool.submit(provision,req_a,a),pool.submit(provision,req_a,a),
             pool.submit(provision,req_b,b)]
    first,retry,second=[int(f.result()) for f in futures]
assert first==retry and first!=second and min(first,second)>2
assert int(sql("select count(*) from public.erp_company;"))==before+2
assert provision(req_a,a)==str(first)
provision(req_a,a,legal="Changed",expected=False)
provision(str(uuid.uuid4()),a,expected=False)
provision(str(uuid.uuid4()),owner(False),expected=False)
provision(str(uuid.uuid4()),(str(uuid.uuid4()),None,None),expected=False)
assert int(sql("select count(*) from public.erp_company;"))==before+2
assert call("/rest/v1/erp_company?select=id",a_token,method="GET")==[{"id":first}]
assert call("/rest/v1/erp_company?select=id",b_token,method="GET")==[{"id":second}]
assert call("/rest/v1/erp_company_access?select=company_id",a_token,method="GET")==[{"company_id":first}]
created=call("/rest/v1/erp_customers",a_token,{"company_id":first,"name":"CI customer"})[0]
assert call("/rest/v1/erp_customers?id=eq."+created["id"],b_token,method="GET")==[]
denied(lambda:call("/rest/v1/erp_customers",b_token,{"company_id":first,"name":"Foreign write"}))
denied(lambda:call("/rest/v1/erp_company_access",a_token,{"user_id":a[0],"company_id":second}))
# A replay must not reactivate a suspended member.
sql("update public.erp_members set active=false where user_id=:'owner'::uuid;",{"owner":a[0]})
assert provision(req_a,a)==str(first)
assert call("/rest/v1/erp_company?select=id",a_token,method="GET")==[]
assert call("/rest/v1/erp_company?select=id",b_token,method="GET")==[{"id":second}]
print("M21_CONTROLLED_ONBOARDING_ATOMIC_ISOLATION_PASS")
