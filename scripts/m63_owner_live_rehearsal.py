"""Owner-only, one-shot live provider rehearsal; NEVER an ERP release approval."""
import argparse
from contextlib import contextmanager
from getpass import getpass, GetPassWarning
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import time
import warnings

from m25_prepare_web_release import prepare
from m63_cloudflare_staging import CloudflareStaging, Transport, PROJECT, BRANCH, ORIGIN, ALIAS, UUID, HostedPropagationPending, hosted_failure
from m63_release_transaction import Release, require
from m30_private_staging_check import denied

ACCOUNT = "38b8ad815d2fbf3b5bd9a4ba15f64850"
TEAM = "floral-rice-8a98.cloudflareaccess.com"
ORIGINAL = "4a050c85-f061-4eb4-8697-380a17b28408"
LOCK = Path.home() / ".infitbooks-maintenance-cloudflare.lock"

def sha(data):
    return hashlib.sha256(data).hexdigest()

@contextmanager
def owner_lock(path=LOCK):
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    try:
        os.close(fd)
        yield
    finally:
        path.unlink()

@contextmanager
def held_lock():
    # Outer exclusive owner_lock spans the entire session; never used by
    # production or by a different invocation.
    yield

def fixture(root, label, healthy):
    folder = root / label
    folder.mkdir()
    # No ERP implementation, database URLs, PII, credentials or network code.
    marker = b"window.maintenanceLabHealthy=true;\n" if healthy else b"window.maintenanceLabHealthy=false;\n"
    (folder / "index.html").write_text("<!doctype html><title>Isolated maintenance test only</title><p>"+label+"</p>", encoding="utf-8")
    (folder / "main.dart.js").write_bytes(marker)
    (folder / "flutter_bootstrap.js").write_text("// Isolated synthetic fixture; no real Flutter bundle.\n", encoding="utf-8")
    revision = hashlib.sha1((label + ":" + root.name).encode()).hexdigest()
    prepare(folder, "staging", revision)
    return Release(revision, sha((folder / "erp-release.json").read_bytes())), folder

def original_state(t):
    p = t.api("GET")
    require(p.get("name")==PROJECT and p.get("subdomain")==PROJECT+".pages.dev"
            and p.get("production_branch")==BRANCH and p.get("source") is None
            and p.get("uses_functions") is False and p.get("domains")==[PROJECT+".pages.dev"],
            "Unsafe project configuration")
    d = p.get("canonical_deployment", {})
    require(isinstance(d, dict) and UUID.fullmatch(d.get("id", ""))
            and d.get("project_name")==PROJECT and d.get("environment")=="production"
            and d.get("uses_functions") is False
            and d.get("latest_stage", {}).get("name")=="deploy"
            and d.get("latest_stage", {}).get("status")=="success",
            "Unknown active deployment")
    require("aliases" in d, "Active alias inventory missing")
    aliases=[] if d["aliases"] is None else d["aliases"]
    require(ALIAS.fullmatch(d.get("url", "")) and isinstance(aliases, list)
            and all(isinstance(x,str) and (x==ORIGIN or ALIAS.fullmatch(x)) for x in aliases),
            "Unknown active URL")
    return d, sorted(set([ORIGIN,d["url"],*aliases]))

def wait_hosted(check):
    # Retry read-only readiness only; never retry uploads, rollbacks, unknown
    # identities, anonymous access failures or authorization failures.
    delays=(3, 5, 10)
    for attempt in range(len(delays)+1):
        try:
            return check()
        except HostedPropagationPending:
            if attempt==len(delays): raise
            print("Hosted readiness pending; rechecking in", delays[attempt], "seconds", flush=True)
            time.sleep(delays[attempt])

def original_probe(t, expected=None, *, settle=False):
    d, origins=original_state(t)
    require(d["id"]==ORIGINAL, "Original fixture not active; do not write")
    hashes={}
    for origin in origins:
        for path in ("/", "/index.html", "/erp-release.json", "/main.dart.js", "/flutter_bootstrap.js"):
            status, loc, _=t.fetch(origin,path,False)
            require(denied(status,loc,TEAM), "Anonymous access not denied")
    for origin in origins:
        status, _, digest=t.fetch(origin,"/",True)
        if status!=200 or not digest:
            require(original_state(t)[0]["id"]==ORIGINAL,"Original changed during probe")
            hosted_failure(origin,"/",status,digest,expected.get(origin) if expected else None,settle)
            raise ValueError("Original authenticated fixture inaccessible")
        hashes[origin]=digest
    require(original_state(t)[0]["id"]==ORIGINAL,"Original changed during probe")
    if len(set(hashes.values()))!=1 or (expected is not None and hashes!=expected):
        if settle and expected is not None and hashes.keys()==expected.keys():
            raise HostedPropagationPending("Restored fixture bytes not ready")
        raise ValueError("Original fixture bytes differ")
    return hashes

def semantic_health(t, adapter, release):
    require(wait_hosted(lambda: adapter.probe(release,settle=True)), "Hosted byte-integrity/access probes failed")
    _, _, origins=adapter.deployment()
    healthy=sha(b"window.maintenanceLabHealthy=true;\n")
    unhealthy=sha(b"window.maintenanceLabHealthy=false;\n")
    expected=sha((Path(adapter.bundles[release])/"main.dart.js").read_bytes())
    require(expected in (healthy,unhealthy),"Unexpected local semantic marker")
    for origin in origins:
        # Do not confuse an HTTP failure with the deliberately unhealthy marker.
        require(t.fetch(origin,"/main.dart.js",True)==(200,None,expected),
                "Semantic marker inaccessible or differs from verified fixture")
    require(adapter.current()==release,"Deployment changed during semantic probe")
    return expected==healthy

def rehearse(t, root, report):
    report["stage"]="original_preflight"
    original_hashes=original_probe(t)
    report["original_preflight"]=True
    base, base_folder=fixture(root,"healthy-seed",True)
    bad, bad_folder=fixture(root,"unhealthy-candidate",False)
    good, good_folder=fixture(root,"healthy-candidate",True)
    # Confirm exact origin before any mutation; unknown upload outcomes never retried.
    known={ORIGINAL}
    live_owned=None
    try:
        require(original_state(t)[0]["id"]==ORIGINAL,"Original changed before seed")
        report["stage"]="seed_upload"
        t.upload(base_folder,base)
        d,_=original_state(t)
        meta=d.get("deployment_trigger",{}).get("metadata",{})
        require(d["id"]!=ORIGINAL and meta.get("commit_hash")==base.revision
                and meta.get("branch")==BRANCH and meta.get("commit_dirty") is False,
                "Seed identity unconfirmed; manual intervention")
        base_id=d["id"]
        known.add(base_id)
        live_owned=base_id
        report["seed_deployment"]=base_id
        for candidate, folder, expected_healthy, name in (
              (bad,bad_folder,False,"failed_health"),(good,good_folder,True,"healthy_promotion")):
            adapter=CloudflareStaging(t,base,candidate,{base:base_folder,candidate:folder},base_id,TEAM,held_lock)
            report["stage"]="seed_verify"
            require(semantic_health(t,adapter,base),"Seed health failed")
            report["seed_verified"]=True
            report["stage"]=name+"_upload"
            adapter.publish(candidate)
            require(adapter.candidate_id is not None,"Candidate deployment unknown")
            live_owned=adapter.candidate_id
            known.add(live_owned)
            report[name+"_deployment"]=live_owned
            report["stage"]=name+"_verify"
            actual=semantic_health(t,adapter,candidate)
            require(actual is expected_healthy,"Unexpected semantic health result")
            report[name]=True
            report["stage"]=name+"_rollback"
            adapter.rollback(base)
            live_owned=base_id
            require(semantic_health(t,adapter,base),"Seed rollback verification failed")
            report[name+"_rollback"]=True
    finally:
        # Never roll back an unrelated or unknown active deployment. If upload
        # did not return confirmation and changed ID, stop for manual recovery.
        d,_=original_state(t)
        if d["id"]!=ORIGINAL:
            require(d["id"]==live_owned and d["id"] in known,"Unknown active ID; manual recovery required")
            result=t.api("POST",f"/deployments/{ORIGINAL}/rollback")
            require(isinstance(result,dict) and result.get("id")==ORIGINAL,"Original rollback unconfirmed")
        report["original_restore_started"]=True
        wait_hosted(lambda: original_probe(t,original_hashes,settle=True))
        report["original_restored"]=True
    report["stage"]="complete"
    return report

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--wrangler",type=Path,required=True,help="Reviewed absolute Wrangler executable path")
    p.add_argument("--output",type=Path,default=Path("m63-live-rehearsal-result.json"))
    a=p.parse_args()
    require(sys.stdin.isatty(),"Run interactively; never pipe credentials")
    require(a.wrangler.is_absolute() and a.wrangler.is_file(),"Reviewed absolute Wrangler executable required")
    require(not a.output.exists(),"Output already exists; choose a new filename")
    print("Only",PROJECT,"; original fixture",ORIGINAL)
    print("Synthetic fixtures only. No ERP deployment, production data, or persistent credentials.")
    require(input("Confirm sole writer, exact isolated Access policy and temporary tokens. Type VERIFY MAINTENANCE ONLY: ")=="VERIFY MAINTENANCE ONLY","Owner confirmation missing")
    report={"scope":"synthetic_live_provider_only","project":PROJECT,"original_deployment":ORIGINAL,"production_activation":False,"pass":False}
    try:
        with owner_lock(), tempfile.TemporaryDirectory(prefix="infit-m63-") as temporary, warnings.catch_warnings():
            warnings.simplefilter("error",GetPassWarning)
            t=Transport(ACCOUNT,getpass("Temporary Cloudflare Pages token: "),
                        getpass("Dedicated Access client ID: "),getpass("Dedicated Access client secret: "),a.wrangler)
            rehearse(t,Path(temporary),report)
        report["pass"]=True
    except Exception:
        # Never print provider response bodies, secrets, or request URLs.
        report["pass"]=False
        report["requires_manual_review"]=True
    finally:
        with a.output.open("x",encoding="utf-8") as f:
            json.dump(report,f,indent=2)
        print("Revoke both temporary credentials now. Result:",a.output)
    return 0 if report["pass"] else 1

if __name__=="__main__":
    sys.exit(main())
