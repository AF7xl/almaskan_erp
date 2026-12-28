import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock
from contextlib import nullcontext
from m62_novel_repair import generate, assess, violations, route_pr, THEME
from m62_seer import request_fix, verify_proposal, PROJECT_ID
from m63_release_transaction import Release, promote
from m64_acceptance import rehearse, evidence, approval
BASE = """  static const radius = 12.0;
  static const sidebarWidth = 244.0;
  static const railWidth = 76.0;
  static const pageWidth = 1680.0;
"""
A=Release("a"*40,"a"*64)
B=Release("b"*40,"b"*64)
C=Release("c"*40,"c"*64)

class Repair(unittest.TestCase):
    def test_unseen_values(self):
        for old,new in [("12.0","-777.0"),("244.0","99999.0"),("76.0","0.0"),("1680.0","1938.0")]:
            with self.subTest(new=new):
                before=BASE.replace(old,new)
                after,name=generate(before)
                self.assertEqual(violations(before),[name])
                self.assertEqual(violations(after),[])
                self.assertEqual(assess(before,after,[THEME]),"candidate_retest_required")
    def test_healthy_and_multiple_block(self):
        for source in [BASE,BASE.replace("12.0","0.0").replace("76.0","0.0")]:
            with self.assertRaises(ValueError): generate(source)
    def test_malicious_candidate(self):
        before=BASE.replace("12.0","-1.0")
        for text in [BASE+"// arbitrary code",BASE.replace("76.0","80.0"),BASE.replace("12.0","99.0")]:
            self.assertNotEqual(assess(before,text,[THEME]),"candidate_retest_required")
    def test_critical_files_review(self):
        self.assertEqual(assess(BASE,BASE,[THEME,"lib/invoices_workspace.dart"]),"founder_and_technical_review")
    def test_pr_fork_stale_and_scope(self):
        repo={"full_name":"AF7xl/almaskan_erp"}
        pr={"state":"open","draft":False,"changed_files":1,
            "base":{"ref":"main","sha":"a"*40,"repo":repo},
            "head":{"sha":"b"*40,"repo":repo}}
        self.assertEqual(route_pr(pr,[{"filename":THEME,"status":"modified"}],"a"*40),"inspect_exact_candidate")
        self.assertEqual(route_pr(pr,[{"filename":"supabase/config.toml","status":"modified"}],"a"*40),"founder_and_technical_review")
        self.assertEqual(route_pr(pr,[],"a"*40),"blocked")
        self.assertEqual(route_pr(pr,[{}],"c"*40),"blocked")
        self.assertEqual(route_pr({**pr,"head":{"sha":"b"*40,"repo":None}},[{}],"a"*40),"blocked")

class Seer(unittest.TestCase):
    def issue(self):
        return {"id":"123","project":{"id":PROJECT_ID,"slug":"infitbooks"},"status":"unresolved"}
    def test_read_only(self):
        call=Mock(side_effect=[self.issue(),{}])
        self.assertEqual(request_fix(call,"123"),"state_read")
        self.assertTrue(all(x.args[0]=="GET" for x in call.call_args_list))
    def test_request_novel_code(self):
        call=Mock(side_effect=[self.issue(),{"sentry_run_id":"f47ac10b-58cc-4372-a567-0e02b2c3d479"}])
        self.assertEqual(request_fix(call,"123",True),"proposal_requested")
        self.assertEqual(call.call_args.args[-1],{"stopping_point":"code_changes"})
    def test_start_returns_run_identity_for_verification(self):
        call=Mock(side_effect=[self.issue(),{"run_id":42,"sentry_run_id":"f47ac10b-58cc-4372-a567-0e02b2c3d479"}])
        self.assertEqual(request_fix(call,"123",True,include_run_id=True),"proposal_requested run_id=42")
    def state(self):
        return {"autofix":{"run_id":42,"status":"COMPLETED",
            "request":{"project_id":PROJECT_ID,"repos":[{"owner":"AF7xl","name":"almaskan_erp","external_id":"7"}]},
            "codebases":{"7":{"file_changes":[{"path":"lib/erp_theme.dart"}]}}}}
    def test_confirm_exact_completed_run(self):
        call=Mock(side_effect=[self.issue(),self.state()])
        self.assertEqual(verify_proposal(call,"123",42),"proposal_generated_requires_independent_retest")
        self.assertTrue(all(x.args[0]=="GET" for x in call.call_args_list))
    def test_no_changes_or_incomplete_not_confirmed(self):
        for status,changes in [("PROCESSING",[{"path":"x"}]),("COMPLETED",[])]:
            state=self.state()
            state["autofix"]["status"]=status
            state["autofix"]["codebases"]["7"]["file_changes"]=changes
            call=Mock(side_effect=[self.issue(),state])
            self.assertEqual(verify_proposal(call,"123",42),"proposal_not_confirmed")
    def test_stale_run_or_foreign_repo_rejected(self):
        stale=self.state()
        stale["autofix"]["run_id"]=41
        foreign=self.state()
        foreign["autofix"]["request"]["repos"][0]["name"]="other"
        for state in [stale,foreign]:
            call=Mock(side_effect=[self.issue(),state])
            with self.assertRaises(ValueError): verify_proposal(call,"123",42)
    def test_wrong_project(self):
        call=Mock(return_value={**self.issue(),"project":{"id":"different"}})
        with self.assertRaises(ValueError): request_fix(call,"123",True)
        self.assertEqual(call.call_count,1)
    def test_ambiguous_submit_no_retry(self):
        call=Mock(side_effect=[self.issue(),{}])
        with self.assertRaises(ValueError): request_fix(call,"123",True)
        self.assertEqual(call.call_count,2)
    def test_unsafe_id(self):
        call=Mock()
        with self.assertRaises(ValueError): request_fix(call,"../123",True)
        call.assert_not_called()

class ReleaseGate(unittest.TestCase):
    def adapter(self, currents):
        x=Mock()
        x.scope="isolated_staging"
        x.lock.return_value=nullcontext()
        x.current.side_effect=currents
        x.probe.return_value=True
        x.verify_bundle.return_value=True
        return x
    def test_promote(self):
        x=self.adapter([A,B])
        self.assertEqual(promote(x,A,B,evidence(B),approval(A,B)),"promoted")
        x.rollback.assert_not_called()
    def test_failure_rollback(self):
        x=self.adapter([A,B,B,A])
        x.probe.side_effect=[True,False,True]
        self.assertEqual(promote(x,A,B,evidence(B),approval(A,B)),"rolled_back")
        x.rollback.assert_called_once_with(A)
    def test_timeout_after_publish(self):
        x=self.adapter([A,B,A])
        x.publish.side_effect=OSError()
        self.assertEqual(promote(x,A,B,evidence(B),approval(A,B)),"rolled_back")
    def test_unknown_active_never_rollback(self):
        x=self.adapter([A,C,C])
        with self.assertRaises(ValueError): promote(x,A,B,evidence(B),approval(A,B))
        x.rollback.assert_not_called()
    def test_missing_approval_or_bad_evidence(self):
        for e,a in [(evidence(B),approval(A,C)),(evidence(C),approval(A,B))]:
            x=self.adapter([A])
            with self.assertRaises(ValueError): promote(x,A,B,e,a)
            x.publish.assert_not_called()
    def test_production_block(self):
        x=self.adapter([A]); x.scope="production"
        with self.assertRaises(ValueError): promote(x,A,B,evidence(B),approval(A,B))
        x.publish.assert_not_called()
    def test_rollback_unverified(self):
        x=self.adapter([A,B,B,A]); x.probe.side_effect=[True,False,False]
        with self.assertRaises(ValueError): promote(x,A,B,evidence(B),approval(A,B))
    def test_real_http(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            for label in ("before","after"):
                p=root/label;p.mkdir()
                for n in ("index.html","main.dart.js","flutter_bootstrap.js"):
                    (p/n).write_text(label)
            report=rehearse(root/"before",root/"after","a"*40,"b"*40)
            self.assertTrue(report["failed_smoke_rolled_back"])
            self.assertTrue(report["healthy_promoted"])
            self.assertFalse(report["hosted"])

if __name__=="__main__": unittest.main()
