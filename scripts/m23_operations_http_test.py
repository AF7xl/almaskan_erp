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


import base64
import hashlib
import hmac
import struct
import time

a,b,op,outsider=owner(),owner(),owner(),owner()
aid=int(provision(str(uuid.uuid4()),a))
bid=int(provision(str(uuid.uuid4()),b))
at,bt,ot,xt=login(a),login(b),login(op),login(outsider)
sql("insert into erp_private.saas_operators(user_id) values(:'user'::uuid);",{"user":op[0]})
overview=lambda token:call("/rest/v1/rpc/erp_saas_operations_overview",token,{})
assert overview(at) is None and overview(ot) is None and overview(xt) is None
denied(lambda:overview(None))
provision(str(uuid.uuid4()),op,expected=False)
def command(token,request,company,action,revision,reason,reference):
    return call("/rest/v1/rpc/erp_saas_operator_command",token,{
      "p_request":request,"p_company":company,"p_action":action,
      "p_revision":revision,"p_reason":reason,"p_reference":reference})
req=str(uuid.uuid4())
for token in (at,ot,xt,None):
    denied(lambda:command(token,req,aid,"start_trial",0,"approved_trial","CI consent"))
# Real local GoTrue TOTP enrollment and challenge; no forged assurance claims.
def enroll(token):
    factor=call("/auth/v1/factors",token,{"factor_type":"totp","friendly_name":"CI operator"})
    secret=factor["totp"]["secret"]
    raw=base64.b32decode(secret+"="*((8-len(secret)%8)%8),casefold=True)
    challenge=call("/auth/v1/factors/"+factor["id"]+"/challenge",token,{})
    counter=int(time.time())//30
    digest=hmac.new(raw,struct.pack(">Q",counter),hashlib.sha1).digest()
    offset=digest[-1]&15
    code=str((struct.unpack(">I",digest[offset:offset+4])[0]&0x7fffffff)%1000000).zfill(6)
    result=call("/auth/v1/factors/"+factor["id"]+"/verify",token,{"challenge_id":challenge["id"],"code":code})
    return result["access_token"],factor["id"]
strong,factor=enroll(ot)
summary=overview(strong)
assert summary["currency"]=="AED" and summary["monthly_price_fils"]==39900
assert summary["summary"]["total_companies"]>=2
assert {aid,bid}<=set(x["id"] for x in summary["companies"])
assert all(x["id"] not in (1,2) for x in summary["companies"])
assert call("/rest/v1/erp_company?select=id",strong,method="GET")==[]
assert call("/rest/v1/erp_customers?select=id",strong,method="GET")==[]
assert overview(ot) is None
result=command(strong,req,aid,"start_trial",0,"approved_trial","CI consent")
assert result==command(strong,req,aid,"start_trial",0,"approved_trial","CI consent")
assert call("/rest/v1/rpc/erp_my_subscription",at,{})["state"]=="trial"
assert call("/rest/v1/rpc/erp_my_subscription",bt,{})["state"]=="unsubscribed"
denied(lambda:command(strong,req,bid,"start_trial",0,"approved_trial","CI consent"))
denied(lambda:command(strong,str(uuid.uuid4()),aid,"start_trial",0,"approved_trial","CI consent"))
denied(lambda:command(strong,str(uuid.uuid4()),1,"start_trial",0,"approved_trial","CI consent"))
hold=str(uuid.uuid4())
assert command(strong,hold,aid,"hold",0,"payment_mismatch","CI case")=={"hold_revision":1}
assert call("/rest/v1/rpc/erp_my_subscription",at,{})["state"]=="billing_review"
assert call("/rest/v1/erp_company?select=id",at,method="GET")==[]
denied(lambda:command(strong,str(uuid.uuid4()),aid,"release_hold",0,"review_resolved","CI case"))
assert command(strong,str(uuid.uuid4()),aid,"release_hold",1,"review_resolved","CI case")=={"hold_revision":2}
assert command(strong,hold,aid,"hold",0,"payment_mismatch","CI case")=={"hold_revision":1}
assert call("/rest/v1/rpc/erp_my_subscription",at,{})["state"]=="trial"
assert sql("select count(*) from erp_private.saas_operator_commands where actor=:'user'::uuid;",{"user":op[0]})=="3"
# Owner and ordinary identities may not directly call underlying privileged APIs.
denied(lambda:call("/rest/v1/rpc/start_saas_trial",at,{"p_request":str(uuid.uuid4()),"p_company":bid}))
sql("update erp_private.saas_operators set active=false where user_id=:'user'::uuid;",{"user":op[0]})
assert overview(strong) is None
denied(lambda:command(strong,str(uuid.uuid4()),bid,"start_trial",0,"approved_trial","CI consent"))
assert call("/rest/v1/rpc/erp_my_subscription",bt,{})["state"]=="unsubscribed"
print("M23_MFA_OPERATOR_ISOLATION_AUDITED_TRIAL_HOLD_REPLAY_PASS")
