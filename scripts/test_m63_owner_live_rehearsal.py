import hashlib
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from m63_owner_live_rehearsal import rehearse, PROJECT, BRANCH, ORIGIN, ORIGINAL, TEAM

class Fake:
    def __init__(self):
        self.active=ORIGINAL
        self.revisions={ORIGINAL:"0"*40}
        self.files={ORIGINAL:{"index.html":b"original"}}
        self.actions=[]
        self.public=False
        self.unknown=False
        self.aliases=[ORIGIN]
    def api(self, method, suffix=""):
        if method=="POST":
            identity=suffix.split("/")[2]
            self.actions.append(("rollback", identity))
            self.active=identity
            return {"id":identity}
        return {"name":PROJECT,"subdomain":PROJECT+".pages.dev","production_branch":BRANCH,
                "source":None,"uses_functions":False,"domains":[PROJECT+".pages.dev"],
                "canonical_deployment":{"id":self.active,"project_name":PROJECT,"environment":"production",
                "uses_functions":False,"url":"https://"+self.active[:8]+"."+PROJECT+".pages.dev","aliases":self.aliases,
                "latest_stage":{"name":"deploy","status":"success"},
                "deployment_trigger":{"metadata":{"branch":BRANCH,"commit_dirty":False,"commit_hash":self.revisions[self.active]}}}}
    def upload(self,folder,release):
        identity=f"{len(self.files):08x}-1111-2222-3333-444444444444"
        self.active=identity
        self.revisions[identity]="f"*40 if self.unknown else release.revision
        self.files[identity]={p.name:p.read_bytes() for p in folder.iterdir()}
        self.actions.append(("upload",identity))
    def fetch(self,origin,path,authenticated):
        if not authenticated: return (200,None,None) if self.public else (302,"https://"+TEAM+"/cdn-cgi/access/login/example",None)
        if path=="/index.html": return (302,"/",None)
        key="index.html" if path=="/" else path.lstrip("/")
        data=self.files[self.active].get(key)
        return (404,None,None) if data is None else (200,None,hashlib.sha256(data).hexdigest())

class Tests(unittest.TestCase):
    def test_full_rehearsal_restores_original(self):
        t=Fake()
        with tempfile.TemporaryDirectory() as tmp:
            report=rehearse(t,Path(tmp),{})
        self.assertEqual(t.active,ORIGINAL)
        self.assertTrue(all(report[k] for k in ("original_preflight","seed_verified","failed_health",
                    "failed_health_rollback","healthy_promotion","healthy_promotion_rollback","original_restored")))
        self.assertEqual([x[0] for x in t.actions],["upload","upload","rollback","upload","rollback","rollback"])
    def test_temporary_hosted_mismatch_retries_read_only(self):
        t=Fake()
        fetch=t.fetch
        mismatches=[]
        def delayed(origin,path,authenticated):
            if t.active!=ORIGINAL and authenticated and path=="/erp-release.json" and not mismatches:
                mismatches.append(True)
                return 200,None,"0"*64
            return fetch(origin,path,authenticated)
        t.fetch=delayed
        with tempfile.TemporaryDirectory() as tmp, patch("m63_owner_live_rehearsal.time.sleep") as sleep:
            report=rehearse(t,Path(tmp),{})
        self.assertTrue(report["original_restored"])
        sleep.assert_called_once_with(3)
        self.assertEqual([x[0] for x in t.actions],["upload","upload","rollback","upload","rollback","rollback"])

    def test_original_rollback_waits_for_exact_original_bytes(self):
        t=Fake()
        fetch=t.fetch
        mismatches=[]
        def delayed(origin,path,authenticated):
            if t.actions and t.active==ORIGINAL and authenticated and path=="/" and not mismatches:
                mismatches.append(True)
                return 200,None,"0"*64
            return fetch(origin,path,authenticated)
        t.fetch=delayed
        with tempfile.TemporaryDirectory() as tmp, patch("m63_owner_live_rehearsal.time.sleep") as sleep:
            report=rehearse(t,Path(tmp),{})
        sleep.assert_called_once_with(3)
        self.assertTrue(report["original_restored"])
        self.assertEqual(len(t.actions),6)

    def test_permanent_mismatch_stops_and_restores(self):
        t=Fake()
        fetch=t.fetch
        def mismatch(origin,path,authenticated):
            if t.active!=ORIGINAL and authenticated and path=="/erp-release.json":
                return 200,None,"0"*64
            return fetch(origin,path,authenticated)
        t.fetch=mismatch
        report={}
        with tempfile.TemporaryDirectory() as tmp, patch("m63_owner_live_rehearsal.time.sleep") as sleep:
            with self.assertRaises(ValueError): rehearse(t,Path(tmp),report)
        self.assertEqual(sleep.call_count,3)
        self.assertEqual(report["stage"],"seed_verify")
        self.assertTrue(report["original_restored"])
        self.assertEqual([x[0] for x in t.actions],["upload","rollback"])

    def test_authorization_failure_never_retries(self):
        t=Fake()
        fetch=t.fetch
        def unauthorized(origin,path,authenticated):
            if t.active!=ORIGINAL and authenticated:
                return 403,None,None
            return fetch(origin,path,authenticated)
        t.fetch=unauthorized
        report={}
        with tempfile.TemporaryDirectory() as tmp, patch("m63_owner_live_rehearsal.time.sleep") as sleep:
            with self.assertRaises(ValueError): rehearse(t,Path(tmp),report)
        sleep.assert_not_called()
        self.assertTrue(report["original_restored"])
        self.assertEqual([x[0] for x in t.actions],["upload","rollback"])

    def test_public_immutable_origin_prevents_readiness_retry(self):
        t=Fake()
        fetch=t.fetch
        def exposed(origin,path,authenticated):
            if t.active!=ORIGINAL and origin!=ORIGIN and not authenticated:
                return 200,None,None
            if t.active!=ORIGINAL and authenticated:
                return 503,None,None
            return fetch(origin,path,authenticated)
        t.fetch=exposed
        with tempfile.TemporaryDirectory() as tmp, patch("m63_owner_live_rehearsal.time.sleep") as sleep:
            with self.assertRaises(ValueError): rehearse(t,Path(tmp),{})
        sleep.assert_not_called()
        self.assertEqual([x[0] for x in t.actions],["upload","rollback"])

    def test_semantic_fetch_failure_not_mistaken_for_unhealthy_marker(self):
        t=Fake()
        fetch=t.fetch
        counts={}
        def denied_marker(origin,path,authenticated):
            if len(t.files)==3 and t.active!=ORIGINAL and authenticated and path=="/main.dart.js":
                key=(t.active,origin)
                counts[key]=counts.get(key,0)+1
                if counts[key]==2: return 401,None,None
            return fetch(origin,path,authenticated)
        t.fetch=denied_marker
        report={}
        with tempfile.TemporaryDirectory() as tmp, patch("m63_owner_live_rehearsal.time.sleep") as sleep:
            with self.assertRaises(ValueError): rehearse(t,Path(tmp),report)
        sleep.assert_not_called()
        self.assertNotIn("failed_health",report)
        self.assertTrue(report["original_restored"])

    def test_nullable_alias_inventory_restores_original(self):
        t=Fake(); t.aliases=None
        with tempfile.TemporaryDirectory() as tmp:
            report=rehearse(t,Path(tmp),{})
        self.assertTrue(report["original_restored"])
        self.assertEqual(t.active,ORIGINAL)

    def test_foreign_alias_prevents_mutation(self):
        t=Fake();t.aliases=["https://foreign.pages.dev"]
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError): rehearse(t,Path(tmp),{})
        self.assertFalse(t.actions)

    def test_anonymous_denial_prevents_mutation(self):
        t=Fake(); t.public=True
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError): rehearse(t,Path(tmp),{})
        self.assertEqual(t.actions,[])
    def test_unconfirmed_upload_never_rolls_back_unknown_id(self):
        t=Fake(); t.unknown=True
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(ValueError): rehearse(t,Path(tmp),{})
        self.assertEqual([x[0] for x in t.actions],["upload"])

if __name__=="__main__": unittest.main()
