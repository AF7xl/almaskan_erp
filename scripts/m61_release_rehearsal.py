"""Local-only atomic demo promotion and rollback. No hosted-provider adapter."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.request import ProxyHandler, build_opener

from m25_prepare_web_release import prepare
from m25_verify_web_release import verify
from m61_controlled_repair import read_json, RECIPE, BEFORE, AFTER, FILE

GOOD = "1" * 40
BAD = "2" * 40
NEXT = "3" * 40
SHA = re.compile(r"[a-f0-9]{40}")
CHECKS = {"repair_retest", "artifact_integrity", "smoke_preflight"}


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def manifest_hash(folder, revision):
    verify(folder, "demo", revision)
    return hashlib.sha256((folder / "erp-release.json").read_bytes()).hexdigest()


def bundle(root, revision, healthy=True):
    folder = root / revision
    folder.mkdir()
    # Deliberately fictional static web release. No ERP/customer records.
    text = f"SYNTHETIC RELEASE {revision}" if healthy else "SYNTHETIC HEALTH FAILURE"
    (folder / "index.html").write_text(text, encoding="utf-8")
    (folder / "main.dart.js").write_text("// synthetic fixture\n", encoding="utf-8")
    (folder / "flutter_bootstrap.js").write_text("// synthetic fixture\n", encoding="utf-8")
    prepare(folder, "demo", revision)
    return folder


class LocalRelease:
    """One isolated tempfile root; immutable demos and an atomic current pointer."""
    def __init__(self, root, baseline):
        self.root = root
        self.current = root / "current.json"
        self.baseline = baseline
        self.baseline_digest = self.identity(baseline)
        self._activate(baseline)

    def folder(self, revision):
        require(isinstance(revision, str) and bool(SHA.fullmatch(revision)), "Invalid revision")
        return self.root / revision

    def identity(self, revision):
        return manifest_hash(self.folder(revision), revision)

    def active(self):
        require(self.current.is_file() and not self.current.is_symlink(), "Invalid pointer")
        obj = json.loads(self.current.read_text())
        require(isinstance(obj, dict) and set(obj) == {"revision"}, "Invalid pointer")
        self.folder(obj["revision"])
        return obj["revision"]

    def _activate(self, revision):
        self.identity(revision)
        with tempfile.NamedTemporaryFile(mode="w", dir=self.root, delete=False) as f:
            json.dump({"revision":revision}, f)
            temp = Path(f.name)
        temp.replace(self.current)

    def smoke(self, expected):
        # Serve real static bytes from the current pointer over loopback, not
        # from external URLs or an artificial always-success health endpoint.
        store = self
        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                if self.path != "/":
                    self.send_error(404)
                    return
                try:
                    content = (store.folder(store.active()) / "index.html").read_bytes()
                except (ValueError, OSError):
                    self.send_error(503)
                    return
                self.send_response(200)
                self.send_header("Content-Type", "text/plain")
                self.send_header("Content-Length", str(len(content)))
                self.end_headers()
                self.wfile.write(content)
            def log_message(self, *_):
                pass
        with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
            worker = threading.Thread(target=server.serve_forever, kwargs={"poll_interval":0.02}, daemon=True)
            worker.start()
            try:
                opener = build_opener(ProxyHandler({}))
                with opener.open(f"http://127.0.0.1:{server.server_port}/", timeout=3) as response:
                    actual = response.read(1024)
                    return response.status == 200 and actual == f"SYNTHETIC RELEASE {expected}".encode()
            except (OSError, ValueError):
                return False
            finally:
                server.shutdown()
                worker.join(timeout=2)

    def promote(self, revision, approval, checks):
        require(isinstance(approval, dict) and set(approval) == {"scope","target","revision","digest","approved"},
                "Missing explicit approval evidence")
        require(approval["scope"] == "synthetic_rehearsal" and approval["target"] == "demo"
                and approval["approved"] is True and approval["revision"] == revision,
                "Approval not bound to this demo")
        require(isinstance(checks, dict) and set(checks) == CHECKS
                and all(v == "passed" for v in checks.values()), "Required checks missing or failed")
        require(self.active() == self.baseline and self.identity(self.baseline) == self.baseline_digest
                and self.smoke(self.baseline), "Last known-good baseline unverified")
        require(self.identity(revision) == approval["digest"], "Candidate digest mismatch")
        self._activate(revision)
        try:
            healthy = self.smoke(revision)
        except (OSError, ValueError):
            healthy = False
        if healthy:
            return "promoted"
        # Re-check known-good bytes before rollback. Never blindly switch to
        # an incompatible database revision: this store has no database.
        require(self.identity(self.baseline) == self.baseline_digest, "Recovery requires intervention")
        self._activate(self.baseline)
        require(self.smoke(self.baseline), "Rollback smoke failed; intervention required")
        return "rolled_back"


def approval(store, revision):
    return {"scope":"synthetic_rehearsal","target":"demo","revision":revision,
            "digest":store.identity(revision),"approved":True}


def rehearsal():
    with tempfile.TemporaryDirectory(prefix="infit-m61-release-") as p:
        root = Path(p)
        bundle(root, GOOD)
        bundle(root, BAD, healthy=False)
        bundle(root, NEXT)
        store = LocalRelease(root, GOOD)
        checks = dict.fromkeys(CHECKS, "passed")
        require(store.smoke(GOOD), "Baseline smoke failed")
        try:
            store.promote(BAD, {**approval(store, BAD), "approved":False}, checks)
        except ValueError:
            require(store.active() == GOOD, "Denied release changed active pointer")
        else:
            raise ValueError("Unapproved release was promoted")
        require(store.promote(BAD, approval(store, BAD), checks) == "rolled_back"
                and store.active() == GOOD and store.smoke(GOOD), "Rollback not verified")
        require(store.promote(NEXT, approval(store, NEXT), checks) == "promoted"
                and store.active() == NEXT and store.smoke(NEXT), "Healthy promotion not verified")
        return {"schema":1,"scope":"synthetic_loopback_demo","baseline_verified":True,
                "unapproved_blocked":True,"unhealthy_promotion_rolled_back":True,
                "rollback_smoke_passed":True,"healthy_promotion_passed":True,
                "hosted_deployment":False,"database_changes":False}


def validate_repair_evidence(report, revision):
    expected = {"schema":1,"scope":"historical_qa_repair_replay",
        "revision":revision,"recipe":RECIPE,"path":FILE,
        "before_sha256":BEFORE,"after_sha256":AFTER,"detected":True,
        "repaired":True,"native_passed":3,"chrome_passed":3,
        "restored_checkout":True,"published_or_deployed":False}
    require(bool(SHA.fullmatch(revision)) and report == expected
            and all(type(report[k]) is type(expected[k]) for k in expected),
            "Exact successful repair evidence required")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--output", type=Path, required=True)
    p.add_argument("--repair-evidence", type=Path, required=True)
    p.add_argument("--revision", required=True)
    args = p.parse_args()
    validate_repair_evidence(read_json(args.repair_evidence), args.revision)
    result = rehearsal()
    result["qa_revision"] = args.revision
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print("M61_LOCAL_RELEASE_REHEARSAL_PASS: approval denial, rollback, and healthy promotion")


if __name__ == "__main__":
    main()
