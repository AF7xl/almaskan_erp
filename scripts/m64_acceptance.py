"""End-to-end synthetic release rehearsal using real immutable static bytes."""
import argparse
from contextlib import contextmanager
import hashlib
import json
from pathlib import Path
import shutil
import tempfile
import threading
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from functools import partial
from urllib.request import build_opener, ProxyHandler

from m25_prepare_web_release import prepare
from m25_verify_web_release import verify
from m63_release_transaction import Release, promote, CHECKS

class Loopback:
    scope = "isolated_staging"
    def __init__(self, root, baseline):
        self.root = root
        self.current_file = root/"active.json"
        self.mutex = threading.Lock()
        self._switch(baseline)
        self.unhealthy = set()

    @contextmanager
    def lock(self):
        if not self.mutex.acquire(blocking=False): raise ValueError("Concurrent promotion")
        try: yield
        finally: self.mutex.release()

    def folder(self, release):
        return self.root/release.revision

    def current(self):
        return Release(**json.loads(self.current_file.read_text()))

    def verify_bundle(self, release):
        try:
            verify(self.folder(release),"demo",release.revision)
            return hashlib.sha256((self.folder(release)/"erp-release.json").read_bytes()).hexdigest() == release.digest
        except (ValueError, OSError, TypeError):
            return False

    def _switch(self, release):
        if not self.verify_bundle(release): raise ValueError("Bundle rejected")
        tmp = self.root/"next.json"
        tmp.write_text(json.dumps(release.__dict__))
        tmp.replace(self.current_file)

    publish = _switch
    rollback = _switch

    def probe(self, release):
        if self.current() != release or not self.verify_bundle(release): return False
        folder = self.folder(release)
        manifest = verify(folder,"demo",release.revision)
        class Handler(SimpleHTTPRequestHandler):
            def log_message(self,*args): pass
        # Fault injection is a missing route, not corruption of approved bytes.
        serving = self.root if release in self.unhealthy else folder
        with ThreadingHTTPServer(("127.0.0.1",0),partial(Handler,directory=str(serving))) as server:
            thread=threading.Thread(target=server.serve_forever,kwargs={"poll_interval":.02},daemon=True)
            thread.start()
            try:
                opener=build_opener(ProxyHandler({}))
                for name in ("index.html","main.dart.js","flutter_bootstrap.js"):
                    with opener.open(f"http://127.0.0.1:{server.server_port}/{name}",timeout=5) as response:
                        if response.status != 200 or hashlib.sha256(response.read()).hexdigest()!=manifest["files"][name]:
                            return False
                return True
            except OSError:
                return False
            finally:
                server.shutdown()
                thread.join(timeout=2)

def bundle(root, source, revision):
    folder=root/revision
    shutil.copytree(source,folder)
    prepare(folder,"demo",revision)
    return Release(revision,hashlib.sha256((folder/"erp-release.json").read_bytes()).hexdigest())

def evidence(release):
    return {"revision":release.revision,"digest":release.digest,"checks":dict.fromkeys(CHECKS,True)}

def approval(base,revision):
    return {"scope":"isolated_staging","baseline":base.revision,"baseline_digest":base.digest,
            "revision":revision.revision,"digest":revision.digest,"approved":True}

def rehearse(base_build,candidate_build,baseline_revision,candidate_revision):
    with tempfile.TemporaryDirectory(prefix="m64-") as tmp:
        root=Path(tmp)
        baseline=bundle(root,base_build,baseline_revision)
        candidate=bundle(root,candidate_build,candidate_revision)
        adapter=Loopback(root,baseline)
        try:
            promote(adapter,baseline,candidate,evidence(candidate),{**approval(baseline,candidate),"approved":False})
        except ValueError: pass
        else: raise ValueError("Unapproved promotion succeeded")
        adapter.unhealthy.add(candidate)
        if promote(adapter,baseline,candidate,evidence(candidate),approval(baseline,candidate)) != "rolled_back":
            raise ValueError("Rollback not verified")
        adapter.unhealthy.clear()
        if promote(adapter,baseline,candidate,evidence(candidate),approval(baseline,candidate))!="promoted":
            raise ValueError("Healthy candidate not promoted")
        return {"scope":"synthetic_loopback","unapproved_blocked":True,"failed_smoke_rolled_back":True,
                "healthy_promoted":True,"hosted":False,"candidate_revision":candidate_revision}

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--baseline",type=Path,required=True)
    p.add_argument("--candidate",type=Path,required=True)
    p.add_argument("--baseline-revision",required=True)
    p.add_argument("--candidate-revision",required=True)
    p.add_argument("--output",type=Path,required=True)
    a=p.parse_args()
    a.output.write_text(json.dumps(rehearse(a.baseline,a.candidate,a.baseline_revision,a.candidate_revision)))
    print("M64_REAL_STATIC_BYTES_ROLLBACK_PASS")

if __name__=="__main__":
    main()
