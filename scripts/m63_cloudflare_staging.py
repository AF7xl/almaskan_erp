"""Cloudflare Pages staging adapter; no default execution or production target.

Only a dedicated Direct Upload test project can be used. The caller must
serialize writers using a protected environment and obtain exact release
evidence/approval outside this adapter before calling promote().
"""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import urllib.error
import urllib.request
from contextlib import contextmanager

from m25_verify_web_release import verify
from m30_private_staging_check import denied, ACCESS_HOST, NoRedirect
from m63_release_transaction import Release, require

PROJECT = "infitbooks-maintenance-staging"
# Cloudflare canonical branch within the isolated Pages project only.
# This is NOT a GitHub branch trigger or the ERP production deployment.
BRANCH = "main"
ORIGIN = "https://" + PROJECT + ".pages.dev"
UUID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
ALIAS = re.compile(r"https://[a-z0-9-]+\."+PROJECT+r"\.pages\.dev")
PATHS = ("erp-release.json","index.html","main.dart.js","flutter_bootstrap.js")


class HostedPropagationPending(ValueError):
    """Only a confirmed deployment's authenticated byte readiness may be retried."""


def hosted_failure(origin, path, status, actual, expected, settle):
    # No response bodies, redirect targets or credential material in diagnostics.
    print("Hosted readiness:", origin, path, "status", status,
          "hash_match", actual == expected, flush=True)
    if settle and (status in (404, 502, 503, 504) or
                   (status == 200 and actual != expected)):
        raise HostedPropagationPending("Hosted bytes not ready")
    return False


class Transport:
    def __init__(self, account, token, access_id, access_secret, wrangler):
        require(bool(re.fullmatch(r"[a-f0-9]{32}",account)), "Invalid account")
        require(all(isinstance(x,str) and x and not any(c.isspace() for c in x)
                    for x in (token,access_id,access_secret)), "Missing scoped credentials")
        self.account,self.token,self.access_id,self.access_secret = account,token,access_id,access_secret
        self.wrangler=Path(wrangler)
        require(self.wrangler.is_absolute() and self.wrangler.is_file(), "Use a reviewed local Wrangler executable")
        self.opener=urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

    def api(self, method, suffix=""):
        require(method=="GET" and suffix in {"","/deployments"} or
                method=="POST" and re.fullmatch(r"/deployments/[0-9a-f-]{36}/rollback",suffix),
                "API operation outside allowed project")
        if method=="POST": require(UUID.fullmatch(suffix.split("/")[2]),"Invalid rollback id")
        url=f"https://api.cloudflare.com/client/v4/accounts/{self.account}/pages/projects/{PROJECT}{suffix}"
        req=urllib.request.Request(url,method=method,headers={"Authorization":"Bearer "+self.token})
        with self.opener.open(req,timeout=30) as response:
            raw=response.read(2_000_001)
        require(len(raw)<=2_000_000,"Oversize API result")
        result=json.loads(raw)
        require(isinstance(result,dict) and result.get("success") is True,"Cloudflare did not confirm")
        return result["result"]

    def fetch(self, origin, path, authenticated):
        require(origin==ORIGIN or ALIAS.fullmatch(origin),"Refuse unknown origin")
        require(path.lstrip("/") in PATHS or path=="/","Unexpected smoke path")
        headers={"Cache-Control":"no-cache","Accept-Encoding":"identity"}
        if authenticated:
            headers.update({"CF-Access-Client-Id":self.access_id,"CF-Access-Client-Secret":self.access_secret})
        req=urllib.request.Request(origin+path,headers=headers)
        try: response=self.opener.open(req,timeout=30)
        except urllib.error.HTTPError as e: response=e
        with response:
            if not authenticated or response.status!=200:
                return response.status,response.headers.get("Location"),None
            # Stream hashes; no hosted contents or auth cookies written to disk.
            h=hashlib.sha256()
            size=0
            while True:
                chunk=response.read(65536)
                if not chunk: break
                size+=len(chunk)
                require(size<=100_000_000,"Unexpectedly large response")
                h.update(chunk)
            return response.status,None,h.hexdigest()

    def upload(self, folder, release):
        # Do not inherit account overrides, proxy configuration, or a repository
        # wrangler.toml. No runtime secrets passed to build artifacts.
        with tempfile.TemporaryDirectory(prefix="infit-cloudflare-upload-") as tmp:
            env={k:os.environ[k] for k in ("PATH","SYSTEMROOT","WINDIR") if k in os.environ}
            env.update({"HOME":tmp,"CI":"true","WRANGLER_SEND_METRICS":"false",
                        "CLOUDFLARE_ACCOUNT_ID":self.account,"CLOUDFLARE_API_TOKEN":self.token})
            result=subprocess.run([str(self.wrangler),"pages","deploy",str(folder.resolve()),
                "--project-name",PROJECT,"--branch",BRANCH,"--commit-hash",release.revision,
                "--commit-dirty=false"],cwd=tmp,env=env,stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=300)
            require(result.returncode==0,"Upload did not confirm; inspect provider, never automatically retry")


class CloudflareStaging:
    scope="isolated_staging"

    def __init__(self, transport, baseline, candidate, bundles, baseline_id, team, lock):
        require(baseline!=candidate and UUID.fullmatch(baseline_id),"Exact baseline deployment required")
        require(ACCESS_HOST.fullmatch(team),"Exact Access team required")
        require(set(bundles)=={baseline,candidate},"Exact two bundles required")
        self.t,self.base,self.candidate,self.bundles=transport,baseline,candidate,bundles
        self.baseline_id,self.team,self.writer_lock=baseline_id,team,lock
        self.candidate_id=None

    @contextmanager
    def lock(self):
        # Caller must provide a real single-writer interprocess/job lock.
        with self.writer_lock():
            yield

    def verify_bundle(self, release):
        try:
            folder=Path(self.bundles[release])
            verify(folder,"staging",release.revision)
            return hashlib.sha256((folder/"erp-release.json").read_bytes()).hexdigest()==release.digest
        except (ValueError,OSError,TypeError,KeyError):
            return False

    def project(self):
        p=self.t.api("GET")
        require(p.get("name")==PROJECT and p.get("subdomain")==PROJECT+".pages.dev"
            and p.get("production_branch")==BRANCH and p.get("source") is None
            and p.get("uses_functions") is False,"Project is not isolated Direct Upload staging")
        require(p.get("domains")==[PROJECT+".pages.dev"],"Unexpected custom domain or missing domain inventory")
        return p

    def deployment(self):
        p=self.project()
        d=p.get("canonical_deployment")
        require(isinstance(d,dict) and UUID.fullmatch(d.get("id","")),"Deployment identity missing")
        require(d.get("environment")=="production" and d.get("project_name")==PROJECT
                and d.get("uses_functions") is False,"Unexpected deployment target")
        meta=d.get("deployment_trigger",{}).get("metadata",{})
        require(meta.get("branch")==BRANCH and meta.get("commit_dirty") is False,"Wrong deployment branch or dirty build")
        require(d.get("latest_stage",{}).get("name")=="deploy" and d["latest_stage"].get("status")=="success",
                "Active deployment is not successful")
        url=d.get("url","")
        require(ALIAS.fullmatch(url),"Deployment alias not allowed")
        require("aliases" in d, "Deployment alias inventory missing")
        # Cloudflare's API explicitly permits null when no aliases are listed.
        # The canonical and immutable deployment origins are still mandatory.
        aliases=[] if d["aliases"] is None else d["aliases"]
        require(isinstance(aliases,list) and all(isinstance(x,str) and (x==ORIGIN or ALIAS.fullmatch(x)) for x in aliases),"Unexpected deployment alias")
        return d,meta.get("commit_hash"),sorted(set([ORIGIN,url,*aliases]))

    def current(self):
        d,revision,_=self.deployment()
        if revision==self.base.revision and d["id"]==self.baseline_id: return self.base
        if revision==self.candidate.revision and self.candidate_id==d["id"]: return self.candidate
        raise ValueError("Unknown active deployment; manual intervention required")

    def probe(self, release, *, settle=False):
        if self.current()!=release or not self.verify_bundle(release): return False
        d,_,origins=self.deployment()
        manifest=verify(Path(self.bundles[release]),"staging",release.revision)
        # Every origin must deny anonymous access before any readiness retry.
        for origin in origins:
            for path in ("/",*("/"+p for p in PATHS)):
                status,location,_=self.t.fetch(origin,path,False)
                if not denied(status,location,self.team):
                    print("Anonymous denial failed:", origin, path, status, flush=True)
                    return False
        for origin in origins:
            for path in PATHS:
                expected=release.digest if path=="erp-release.json" else manifest["files"][path]
                urlpath="/" if path=="index.html" else "/"+path
                status,_,actual=self.t.fetch(origin,urlpath,True)
                if status!=200 or actual!=expected:
                    require(self.current()==release and self.deployment()[0]["id"]==d["id"],
                            "Deployment identity changed during probe")
                    return hosted_failure(origin,urlpath,status,actual,expected,settle)
        # Detect concurrent or delayed deployment before returning.
        return self.current()==release and self.deployment()[0]["id"]==d["id"]

    def publish(self, release):
        require(release==self.candidate and self.current()==self.base and self.verify_bundle(release),
                "Stale candidate or baseline")
        # Upload is a mutating operation. If command times out or returns an
        # error do not infer a new deployment's identity from SHA alone.
        self.t.upload(Path(self.bundles[release]),release)
        d,revision,_=self.deployment()
        require(revision==release.revision and d["id"]!=self.baseline_id,"Upload identity not confirmed")
        self.candidate_id=d["id"]

    def rollback(self, release):
        require(release==self.base and self.current()==self.candidate and self.verify_bundle(release),
                "Rollback target must be the verified baseline")
        result=self.t.api("POST",f"/deployments/{self.baseline_id}/rollback")
        require(isinstance(result,dict) and result.get("id")==self.baseline_id,"Rollback response not confirmed")
        require(self.current()==self.base,"Rollback not independently verified")

