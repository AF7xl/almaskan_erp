import json
import unittest
from m62_failure_evidence import confirmed

EVENTS=[{"type":"suite","suite":{"id":1,"path":"/repo/test/m62_theme_invariants_test.dart"}},
        {"type":"testStart","test":{"id":2,"suiteID":1,"name":"independent presentation safety invariants"}},
        {"type":"error","testID":2,"error":"Expected 8..16. M62 radius invariant"},
        {"type":"testDone","testID":2,"result":"failure"},
        {"type":"done","success":False}]

def lines(events): return "\n".join(json.dumps(e) for e in events)

class Evidence(unittest.TestCase):
    def test_non_object_protocol_and_exact_failure(self):
        self.assertTrue(confirmed(lines([[],None,*EVENTS]),"radius"))
    def test_wrong_marker(self):
        self.assertFalse(confirmed(lines(EVENTS),"railWidth"))
    def test_unrelated_failure(self):
        self.assertFalse(confirmed(lines([*EVENTS,{"type":"testDone","testID":3,"result":"error"}]),"radius"))
    def test_unrelated_assertion(self):
        e=[dict(x) for x in EVENTS];e[2]["testID"]=3
        self.assertFalse(confirmed(lines(e),"radius"))
    def test_incomplete(self):
        self.assertFalse(confirmed(lines(EVENTS[:-1]),"radius"))
