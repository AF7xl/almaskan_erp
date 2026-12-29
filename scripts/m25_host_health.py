"""Read-only static hosting smoke test; never send credentials or follow redirects."""
import json
import re
import urllib.request
from urllib.parse import urlsplit
import sys

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None

def check(base,target,commit,opener=None):
    u=urlsplit(base)
    if (u.scheme!="https" or not u.hostname or u.username or u.password or u.port
        or u.path not in {"","/"} or u.query or u.fragment):
        raise ValueError("HTTPS origin required")
    if target not in {"staging","staging-operator","production","operator","demo"} or not re.fullmatch(r"[a-f0-9]{40}",commit):
        raise ValueError("Invalid expected release")
    opener=opener or urllib.request.build_opener(NoRedirect())
    def fetch(path,limit):
        req=urllib.request.Request(base.rstrip("/")+path,headers={"User-Agent":"ERP-release-health/1","Cache-Control":"no-cache"})
        with opener.open(req,timeout=15) as response:
            if response.status!=200:raise ValueError("Unexpected response")
            body=response.read(limit+1)
            if len(body)>limit:raise ValueError("Oversized response")
            return response.headers,body
    headers,body=fetch("/index.html",1024*1024)
    if b"flutter_bootstrap.js" not in body:raise ValueError("Not expected Flutter entry point")
    for name,value in {"X-Content-Type-Options":"nosniff","X-Frame-Options":"DENY"}.items():
        if headers.get(name,"").lower()!=value.lower():raise ValueError("Security header absent")
    _,body=fetch("/erp-release.json",2000000)
    data=json.loads(body)
    if data.get("schema")!=1 or data.get("target")!=target or data.get("commit")!=commit:
        raise ValueError("Unexpected deployed revision")
    return True

if __name__=="__main__":
    try:
        if len(sys.argv)!=4:raise ValueError("Expected origin, target, commit")
        check(*sys.argv[1:])
        print("M25_STATIC_HOST_HEALTH_PASS")
    except Exception:
        raise SystemExit("Static hosting health check failed; inspect deployment privately.")
