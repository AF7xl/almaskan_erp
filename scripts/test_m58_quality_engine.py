import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
import subprocess
import m58_quality_engine as q

SHA = "a" * 40

def events(*rows):
    return "\n".join(json.dumps(r) for r in rows)

def result(n=1, status="success", **extra):
    return dict(type="testDone", testID=n, result=status, **extra)

def done(success=True):
    return dict(type="done", success=success)

class QualityTests(unittest.TestCase):
    def test_pass(self):
        self.assertEqual(q.classify(events(result(), done()), 0), ("passed", {"passed":1}))

    def test_failure_even_with_exit_zero(self):
        self.assertEqual(q.classify(events(result(status="failure"), done()), 0)[0], "failed")

    def test_failed_file_is_allowlisted_without_raw_test_name(self):
        output=events({"type":"suite","suite":{"id":3,"path":"/test/invoice_editor_test.dart"}},
                      {"type":"testStart","test":{"id":1,"suiteID":3,"name":"PRIVATE"}},
                      result(status="failure"),done(False))
        state,counts=q.classify(output,1,["invoice_editor_test.dart"])
        self.assertEqual(state,"failed")
        self.assertEqual(counts["failed_files"],["invoice_editor_test.dart"])
        self.assertNotIn("PRIVATE",str(counts))
        self.assertNotIn("failed_files",q.classify(output,1,[])[1])

    def test_zero_or_incomplete_evidence_blocks(self):
        for output, code in [(events(done()), 0), (events(result()),0),
                             (events(result(),done()), 1), ("unexpected error",1),
                             (events(result(),result(),done()),0)]:
            with self.subTest(output=output, code=code):
                self.assertEqual(q.classify(output,code)[0],"blocked")

    def test_skips_and_hidden_tests_are_not_passes(self):
        self.assertEqual(q.classify(events(result(skipped=True),done()),0)[0],"blocked")
        self.assertEqual(q.classify(events(result(hidden=True),done()),0)[0],"blocked")

    def test_missing_suite_and_source_locations(self):
        name="invoice_editor_test.dart"
        suite={"type":"suite","suite":{"id":3,"path":"/test/"+name}}
        test={"type":"testStart","test":{"id":1,"suiteID":3}}
        self.assertEqual(q.classify(events(suite,test,result(),done()),0,[name,"other_test.dart"])[0],"blocked")
        error={"type":"error","error":"PRIVATE", "stackTrace":"/checkout/test/"+name+":42:1\n/other/test/private_test.dart:99:1"}
        status,counts=q.classify(events(suite,test,error,result(status="failure"),done(False)),1,[name])
        self.assertEqual(status,"failed")
        self.assertEqual(counts["locations"],[name+":42"])
        self.assertNotIn("PRIVATE",str(counts))

    def test_timeout_does_not_stop_other_modules(self):
        with patch.object(q.subprocess,"run",side_effect=subprocess.TimeoutExpired("flutter",300)):
            self.assertEqual(q.run_group(Path("."),["x_test.dart"]),("blocked",{}))

    def test_inventory_guards(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d); (root/"scripts").mkdir(); (root/"test").mkdir()
            groups={name:[name+"_test.dart"] for name in q.MODULES}
            for group in groups.values():
                (root/"test"/group[0]).touch()
            path=root/"scripts/m58_quality_manifest.json"
            path.write_text(json.dumps({"schema":1,"groups":groups}))
            self.assertEqual(q.inventory(root),groups)
            (root/"test/unclassified_test.dart").touch()
            with self.assertRaises(ValueError):
                q.inventory(root)

    def test_injection_and_partial_report(self):
        report={"schema":1,"scope":"synthetic_flutter","commit":SHA,"complete":False,
                "modules":[{"module":"invoices","status":"failed","files":1,
                            "passed":0,"failed":1,"skipped":0,"raw":"PRIVATE_DATA"}]}
        body=q.issue_text(report,SHA,"123","1")
        self.assertIn("invoices: failed",body)
        self.assertIn("account: blocked",body)
        self.assertNotIn("PRIVATE_DATA",body)
        report["modules"][0]["module"]="SECRET"
        with self.assertRaises(ValueError):
            q.issue_text(report,SHA,"123","1")

    def test_complete_valid_pass_no_issue(self):
        report={"schema":1,"scope":"synthetic_flutter","commit":SHA,"complete":True,
                "modules":[{"module":m,"status":"passed","files":len(json.loads((Path(q.__file__).parent / "m58_quality_manifest.json").read_text())["groups"][m]),
                            "passed":1,"failed":0,"skipped":0} for m in q.MODULES]}
        self.assertEqual(q.issue_text(report,SHA,"123","1"),"")
        report["modules"][0]["passed"]=0
        with self.assertRaises(ValueError):
            q.issue_text(report,SHA,"123","1")

if __name__=="__main__":
    unittest.main()
