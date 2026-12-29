import hashlib
from pathlib import Path
import tempfile
import unittest
from contextlib import nullcontext
from m25_prepare_web_release import prepare
from m63_release_transaction import Release,promote
from m63_cloudflare_staging import CloudflareStaging, PROJECT,BRANCH,ORIGIN,PATHS
from m64_acceptance import approval,evidence

ID_A="aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa"
ID_B="bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb"
TEAM="infitbooks.cloudflareaccess.com"

class FakeProvider:
    def __init__(self,base,candidate,bundles):
        self.base,self.candidate,self.bundles=base,candidate,bundles
        self.active=base
        self.actions=[]
        self.public=False
        self.bad_candidate=False
        self.git_source=None
        self.wrong_domains=False
        self.foreign=False
        self.rollback_fail=False
        self.project_branch=BRANCH
        self.project_name=PROJECT
        self.deployment_branch=BRANCH
        self.aliases=[ORIGIN]

    def api(self,method,suffix=""):
        if method=="POST":
            self.actions.append(("rollback",suffix))
            if self.rollback_fail: raise OSError("provider unavailable")
            self.active=self.base
            return {"id":ID_A}
        revision=self.active.revision
        return {"name":self.project_name,"subdomain":PROJECT+".pages.dev","production_branch":self.project_branch,
            "source":self.git_source,"uses_functions":False,
            "domains":["example.com"] if self.wrong_domains else [PROJECT+".pages.dev"],
            "canonical_deployment":{"id":ID_A if self.active==self.base else ID_B,
                "environment":"production","project_name":PROJECT,"uses_functions":False,
                "latest_stage":{"name":"deploy","status":"success"},
                "aliases":self.aliases,"url":"https://"+("aaa" if self.active==self.base else "bbb")+"."+PROJECT+".pages.dev",
                "deployment_trigger":{"metadata":{"branch":self.deployment_branch,"commit_dirty":False,
                   "commit_hash":"f"*40 if self.foreign else revision}}}}

    def upload(self,folder,release):
        self.actions.append(("upload",release))
        self.active=release

    def fetch(self,origin,path,authenticated):
        if not authenticated:
            return (200,None,None) if self.public else (302,"https://"+TEAM+"/cdn-cgi/access/login/abc",None)
        if self.bad_candidate and self.active==self.candidate and path=="/main.dart.js":
            return 200,None,"0"*64
        if path=="/index.html": return 302,"/",None
        return 200,None,hashlib.sha256((self.bundles[self.active]/("index.html" if path=="/" else path.lstrip("/"))).read_bytes()).hexdigest()

class Tests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.bundles={}
        rs=[]
        for i in ["a","b"]:
            p=Path(self.tmp.name)/i;p.mkdir()
            for n in PATHS[1:]: (p/n).write_text(i+n)
            prepare(p,"staging",i*40)
            r=Release(i*40,hashlib.sha256((p/"erp-release.json").read_bytes()).hexdigest())
            self.bundles[r]=p;rs.append(r)
        self.a,self.b=rs
        self.provider=FakeProvider(self.a,self.b,self.bundles)
        self.adapter=CloudflareStaging(self.provider,self.a,self.b,self.bundles,ID_A,TEAM,nullcontext)

    def run_release(self):
        return promote(self.adapter,self.a,self.b,evidence(self.b),approval(self.a,self.b))

    def test_upload_and_authenticated_probe(self):
        self.assertEqual(self.run_release(),"promoted")
        self.assertEqual(self.provider.actions,[("upload",self.b)])

    def test_nullable_alias_inventory_passes(self):
        self.provider.aliases=None
        self.assertEqual(self.run_release(),"promoted")

    def test_invalid_alias_inventory_blocks(self):
        for aliases in (["https://foreign.pages.dev"], [None], "not-a-list"):
            with self.subTest(aliases=aliases):
                self.provider.aliases=aliases
                with self.assertRaises(ValueError): self.run_release()
                self.assertEqual(self.provider.actions,[])

    def test_bad_candidate_rollback_api(self):
        self.provider.bad_candidate=True
        self.assertEqual(self.run_release(),"rolled_back")
        self.assertEqual(self.provider.actions,[("upload",self.b),("rollback","/deployments/"+ID_A+"/rollback")])

    def test_public_baseline_denied(self):
        self.provider.public=True
        with self.assertRaises(ValueError): self.run_release()
        self.assertFalse(self.provider.actions)

    def test_dedicated_project_uses_actual_canonical_branch(self):
        self.assertEqual(PROJECT,"infitbooks-maintenance-staging")
        self.assertEqual(BRANCH,"main")

    def test_wrong_project_or_branch_rejected(self):
        for attr,value in [("project_name","infitbooks-staging"),
                           ("project_branch","maintenance-staging"),
                           ("deployment_branch","maintenance-staging")]:
            with self.subTest(attr=attr):
                prior=getattr(self.provider,attr)
                setattr(self.provider,attr,value)
                try:
                    with self.assertRaises(ValueError): self.run_release()
                    self.assertFalse(self.provider.actions)
                finally:
                    setattr(self.provider,attr,prior)

    def test_wrong_project_domains(self):
        self.provider.wrong_domains=True
        with self.assertRaises(ValueError): self.run_release()
        self.assertFalse(self.provider.actions)

    def test_git_autodeploy_rejected(self):
        self.provider.git_source={"type":"github"}
        with self.assertRaises(ValueError): self.run_release()
        self.assertFalse(self.provider.actions)

    def test_unknown_active_rejected(self):
        self.provider.foreign=True
        with self.assertRaises(ValueError): self.run_release()
        self.assertFalse(self.provider.actions)

    def test_tampered_bundle_rejected(self):
        (self.bundles[self.b]/"main.dart.js").write_text("changed")
        with self.assertRaises(ValueError): self.run_release()
        self.assertFalse(self.provider.actions)

    def test_rollback_provider_failure_requires_intervention(self):
        self.provider.bad_candidate=True
        self.provider.rollback_fail=True
        with self.assertRaises(OSError): self.run_release()
        self.assertEqual(len(self.provider.actions),2)

if __name__=="__main__": unittest.main()

