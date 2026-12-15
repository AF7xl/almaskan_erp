"""Disposable local project quarantine boundary acceptance. No hosted use."""
import base64
import hashlib
import json
from m18_file_inspection import inspect
import secrets
import sys
import urllib.error
import urllib.request
import uuid
from urllib.parse import urlparse

cfg=json.load(sys.stdin)
base=cfg["API_URL"].rstrip("/")
p=urlparse(base)
if p.scheme!="http" or p.hostname not in ("localhost","127.0.0.1") or p.port!=54321 or p.username or p.password or p.path or p.query or p.fragment:
    raise SystemExit("REFUSED: disposable local stack only")
anon=cfg.get("ANON_KEY") or cfg.get("PUBLISHABLE_KEY")
service=cfg.get("SERVICE_ROLE_KEY") or cfg.get("SECRET_KEY")
assert anon and service
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
def call(path,token=None,data=None,method="POST",admin=False,raw=False):
    key=service if admin else anon
    req=urllib.request.Request(base+path,method=method,data=data if raw else None if data is None else json.dumps(data).encode(),
        headers={"apikey":key,"Authorization":"Bearer "+(token or key),"Content-Type":"image/png" if raw else "application/json","Prefer":"return=representation","x-upsert":"false"})
    with opener.open(req,timeout=20) as response:
        result=response.read()
        return result if raw else json.loads(result) if result else None
def denied(fn):
    try:
        fn()
    except urllib.error.HTTPError as exc:
        assert exc.code in (400,401,403,404,409),exc.code
        return
    raise AssertionError("Unexpected access")
def admin_for(company):
    email="ci-quarantine-"+uuid.uuid4().hex+"@example.com"
    password=secrets.token_urlsafe(24)
    u=call("/auth/v1/admin/users",data={"email":email,"password":password,"email_confirm":True},admin=True)["id"]
    call("/rest/v1/erp_members",data={"user_id":u,"company_id":company,"display_name":"CI quarantine admin","role":"admin"},admin=True)
    call("/rest/v1/erp_company_access",data={"company_id":company,"user_id":u},admin=True)
    return call("/auth/v1/token?grant_type=password",data={"email":email,"password":password})["access_token"]
a,b=admin_for(1),admin_for(2)
customer=call("/rest/v1/erp_customers",a,{"company_id":1,"name":"CI quarantine customer"})[0]
project=call("/rest/v1/erp_projects",a,{"company_id":1,"customer_id":customer["id"],"name":"CI quarantine project"})[0]
name="1/"+project["id"]+"/"+str(uuid.uuid4())+"_fixture.png"
foreign="2/"+project["id"]+"/"+str(uuid.uuid4())+"_foreign.png"
# Deliberately unverified bytes with claimed MIME. They must not be readable.
data=b"synthetic unscanned fixture"
quarantine="/storage/v1/object/erp-project-quarantine/"
approved="/storage/v1/object/erp-project-files/"
read="/storage/v1/object/authenticated/erp-project-quarantine/"
denied(lambda:call(quarantine+name,b,data,raw=True))
denied(lambda:call(quarantine+foreign,b,data,raw=True))
denied(lambda:call(quarantine+name,None,data,raw=True))
denied(lambda:call(approved+name,a,data,raw=True))
call(quarantine+name,a,data,raw=True)
assert call(read+name,admin=True,method="GET",raw=True)==data
denied(lambda:call(read+name,a,method="GET",raw=True))
denied(lambda:call(read+name,b,method="GET",raw=True))
denied(lambda:call(quarantine+name,a,b"replacement",method="PUT",raw=True))
denied(lambda:call(quarantine+name,a,b"replacement",raw=True))
# No signed download authorization for the uploader.
denied(lambda:call("/storage/v1/object/sign/erp-project-quarantine/"+name,a,{"expiresIn":60}))
# Trusted disposable worker rehearsal. Real Storage bytes are inspected by
# the format checker and a simulated scanner, not a real malware daemon.
# Never promote the unverified/invalid fixture.
bad=call(read+name,admin=True,method="GET",raw=True)
assert inspect(bad,"png",lambda _:"clean").decision=="rejected"
denied(lambda:call("/storage/v1/object/authenticated/erp-project-files/"+name,a,method="GET",raw=True))
clean_name="1/"+project["id"]+"/"+str(uuid.uuid4())+"_clean.png"
png=base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAlgAAABkAQAAAAByOnOOAAAAHklEQVR42u3BMQEAAADCoPVPbQwfoAAAAAAAAAB4GB2wAAHeyYHiAAAAAElFTkSuQmCC")
call(quarantine+clean_name,a,png,raw=True)
actual=call(read+clean_name,admin=True,method="GET",raw=True)
assert inspect(actual,"png",lambda _:"unavailable").decision=="quarantined"
denied(lambda:call("/storage/v1/object/authenticated/erp-project-files/"+clean_name,a,method="GET",raw=True))
verdict=inspect(actual,"png",lambda _:"clean")
assert verdict.decision=="clean" and verdict.sha256==hashlib.sha256(actual).hexdigest()
# Only this local trusted fixture writes to approved storage after the check.
# No overwrite and exact-byte verification after promotion.
call(approved+clean_name,data=actual,admin=True,raw=True)
assert call("/storage/v1/object/authenticated/erp-project-files/"+clean_name,a,method="GET",raw=True)==actual
denied(lambda:call("/storage/v1/object/authenticated/erp-project-files/"+clean_name,b,method="GET",raw=True))
denied(lambda:call(approved+clean_name,data=b"overwrite",admin=True,raw=True))
print("M18_QUARANTINE_PROMOTION_FIXTURE_PASS")
call("/auth/v1/logout?scope=local",a)
newname="1/"+project["id"]+"/"+str(uuid.uuid4())+"_revoked.png"
denied(lambda:call(quarantine+newname,a,data,raw=True))
print("M18_PROJECT_QUARANTINE_BOUNDARY_PASS")
