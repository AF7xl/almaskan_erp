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


a,b,v=owner(),owner(),owner()
aid=int(provision(str(uuid.uuid4()),a))
bid=int(provision(str(uuid.uuid4()),b))
at,bt,vt=login(a),login(b),login(v)
for company in (aid,bid):
    sql("select erp_private.start_saas_trial(gen_random_uuid(),:'company'::integer);",{"company":company})
def project(token,company,name):
    customer=call("/rest/v1/erp_customers",token,{"company_id":company,"name":"CI customer"})[0]
    return call("/rest/v1/erp_projects",token,{"company_id":company,"customer_id":customer["id"],"name":name})[0]
pa=project(at,aid,"Visible project")
pb=project(bt,bid,"Foreign project")
def viewer(request,company,approver,target,action,revision,name="",expected=True):
    return sql("select erp_private.manage_project_viewer(:'request'::uuid,:'company'::integer,:'approver'::uuid,:'target'::uuid,:'action',:'revision'::integer,:'name');",
      {"request":request,"company":company,"approver":approver[0],"target":target[0],"action":action,"revision":revision,"name":name},expected)
def workspace(token):
    return call("/rest/v1/rpc/erp_my_project_viewer_workspace",token,{})
assert workspace(vt) is None
denied(lambda:workspace(None))
viewer(str(uuid.uuid4()),aid,b,v,"add",0,"Viewer",False)
viewer(str(uuid.uuid4()),aid,a,b,"add",0,"Viewer",False)
req=str(uuid.uuid4())
assert viewer(req,aid,a,v,"add",0,"Viewer")=="1"
assert viewer(req,aid,a,v,"add",0,"Viewer")=="1"
assert workspace(vt)=={"state":"active","display_name":"Viewer","projects":[{"project_number":pa["project_number"],"name":"Visible project","status":pa["status"]}]}
for table in ("erp_projects","erp_company","erp_customers","erp_members","erp_company_access","erp_quotes","erp_expenses"):
    assert call("/rest/v1/"+table+"?select=*",vt,method="GET")==[],table
denied(lambda:call("/rest/v1/erp_projects",vt,{"company_id":aid,"name":"Forbidden"}))
denied(lambda:call("/rest/v1/rpc/erp_my_project_viewer_workspace",vt,{"p_company":bid}))
provision(str(uuid.uuid4()),v,expected=False)
sql("select erp_private.manage_erp_team_member(gen_random_uuid(),:'company'::integer,:'owner'::uuid,:'viewer'::uuid,'add',0,'Escalation');",{"company":aid,"owner":a[0],"viewer":v[0]},False)
suspend=str(uuid.uuid4())
assert viewer(suspend,aid,a,v,"suspend",1)=="2"
assert workspace(vt) is None
assert viewer(req,aid,a,v,"add",0,"Viewer")=="1"
assert workspace(vt) is None
assert viewer(str(uuid.uuid4()),aid,a,v,"reactivate",2)=="3"
assert workspace(vt) is None
fresh=login(v)
assert workspace(fresh)["state"]=="active"
sql("update erp_private.saas_trials set starts_on=(now() at time zone 'Asia/Dubai')::date-14,ends_before=(now() at time zone 'Asia/Dubai')::date where company_id=:'company'::integer;",{"company":aid})
assert workspace(fresh)=={"state":"restricted","projects":[]}
assert call("/rest/v1/erp_company?select=id",bt,method="GET")==[{"id":bid}]
print("M21_LIMITED_PROJECT_VIEWER_SCOPE_REVOCATION_ENTITLEMENT_PASS")
