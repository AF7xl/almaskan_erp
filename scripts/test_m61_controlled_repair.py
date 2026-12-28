import json
from pathlib import Path
import unittest
from unittest.mock import patch

import m61_controlled_repair as m
from m58_quality_engine import MODULES


def output(error='Found 0 widgets with text "Practice invoices": []>', extra=False):
    events = [
        {"type":"suite","suite":{"id":1,"path":"test/"+m.NAME}},
        {"type":"testStart","test":{"id":1,"suiteID":1,"name":"real provider sandbox opens safely and modes isolate outgoing tabs"}},
        {"type":"error","testID":1,"error":error},
        {"type":"testDone","testID":1,"result":"failure"},
    ]
    if extra:
        events += [{"type":"testStart","test":{"id":2,"suiteID":1}},
                   {"type":"error","testID":2,"error":"unrelated"},
                   {"type":"testDone","testID":2,"result":"failure"}]
    events += [{"type":"done","success":False}]
    return "\n".join(json.dumps(e) for e in events)


class RepairPolicyTests(unittest.TestCase):
    def setUp(self):
        manifest = Path(m.__file__).parent / "m58_quality_manifest.json"
        if not manifest.exists():
            import m58_quality_engine
            manifest = Path(m58_quality_engine.__file__).parent / "m58_quality_manifest.json"
        groups = json.loads(manifest.read_text())["groups"]
        self.revision = "a"*40
        self.report = {"schema":1,"scope":"synthetic_flutter","commit":self.revision,
            "complete":True,"modules":[{"module":name,"status":"passed","files":len(groups[name]),
              "passed":1,"failed":0,"skipped":0,"failed_files":[]} for name in MODULES]}

    def fail(self, module, files):
        for row in self.report["modules"]:
            if row["module"] == module:
                row.update(status="failed",failed=1,failed_files=files)
                return

    def test_green_no_action(self):
        self.assertEqual(m.route_m58(self.report,self.revision),"no_action")

    def test_known_test_only_failure_requests_reproduction_not_edit(self):
        self.fail("einvoice",[m.NAME])
        self.assertEqual(m.route_m58(self.report,self.revision),"reproduce_exact_recipe")

    def test_missing_failed_file_does_not_authorize_repair(self):
        self.fail("einvoice",[])
        self.assertEqual(m.route_m58(self.report,self.revision),"founder_and_technical_review")

    def test_financial_incident_requires_founder(self):
        self.fail("finance",[])
        self.assertEqual(m.route_m58(self.report,self.revision),"founder_and_technical_review")

    def test_other_low_risk_incident_manual(self):
        self.fail("presentation",[])
        self.assertEqual(m.route_m58(self.report,self.revision),"manual_investigation")

    def test_invalid_and_incomplete_block(self):
        self.assertEqual(m.route_m58(self.report,"b"*40),"blocked")
        self.report["complete"]=False
        self.assertEqual(m.route_m58(self.report,self.revision),"blocked")

    def test_exact_failure_only(self):
        self.assertTrue(m.exact_failure(output(),1))
        self.assertFalse(m.exact_failure(output("different error"),1))
        self.assertFalse(m.exact_failure(output(extra=True),1))
        self.assertFalse(m.exact_failure(output(),0))

    def test_flutter_print_protocol_and_wrong_test(self):
        events=[json.loads(x) for x in output().splitlines()]
        events[2]={"type":"print","testID":1,"message":events[2]["error"]}
        events.insert(3,{"type":"error","testID":1,"error":"Test failed. See exception logs above."})
        wire=lambda: "\n".join(json.dumps(e) for e in events)
        self.assertTrue(m.exact_failure(wire(),1))
        events[1]["test"]["name"]="unrelated test"
        self.assertFalse(m.exact_failure(wire(),1))

    def test_recipe_refuses_changed_source(self):
        with self.assertRaises(ValueError):
            m.repair(b"other source",output(),1)

    def test_recipe_changes_only_approved_tokens(self):
        old = b"expect("+m.OLD+b");\nexpect("+m.OLD+b");\n"
        new = old.replace(m.OLD,m.NEW)
        with patch.object(m,"BEFORE",m.digest(old)),patch.object(m,"AFTER",m.digest(new)):
            self.assertEqual(m.repair(old,output(),1),new)
            with self.assertRaises(ValueError):
                m.repair(old,output(extra=True),1)

    def test_job_routes_require_exact_complete_revision(self):
        data = {"jobs":[{"name":name,"head_sha":self.revision,
                     "status":"completed","conclusion":"success"} for name in m.JOBS]}
        self.assertEqual(m.route_jobs(data,self.revision),"no_action")
        data["jobs"][0]["conclusion"]="failure"
        self.assertEqual(m.route_jobs(data,self.revision),"founder_and_technical_review")
        data["jobs"][0]["head_sha"]="b"*40
        self.assertEqual(m.route_jobs(data,self.revision),"blocked")


if __name__ == "__main__":
    unittest.main()
