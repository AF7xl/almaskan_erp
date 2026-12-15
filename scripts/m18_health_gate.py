"""M18 read-only health report evaluator. No network, database writes or secrets.

Pipe a fresh result of m18_security_health.sql into this program. Exit 0 only
for a structurally valid healthy report. Exit 2 for security drift or
unavailable/invalid input. Output is safe for restricted operator logs.
An external scheduler/notification destination is still required.
"""
import json
import sys
import unittest

ZERO = ("unprotected_public_tables", "non_invoker_public_views",
        "anonymous_erp_access", "anonymous_erp_functions", "public_buckets")
COUNTS = ZERO + ("session_policies", "active_audit_triggers",
                 "audit_events_last_24h", "access_changes_last_24h")
FLAGS = ("client_audit_write", "production_einvoice_enabled")

def evaluate(report):
    if not isinstance(report, dict):
        return ["invalid_report"]
    problems = []
    for key in COUNTS:
        value = report.get(key)
        if type(value) is not int or value < 0:
            problems.append("invalid:" + key)
        elif key in ZERO and value != 0:
            problems.append("exposure:" + key)
        elif key == "session_policies" and value != 3:
            problems.append("session_policy_drift")
        elif key == "active_audit_triggers" and value < 22:
            problems.append("audit_trigger_drift")
    for key in FLAGS:
        if report.get(key) is not False:
            problems.append("unsafe_or_unknown:" + key)
    if (type(report.get("access_changes_last_24h")) is int and
        type(report.get("audit_events_last_24h")) is int and
        report["access_changes_last_24h"] > report["audit_events_last_24h"]):
        problems.append("inconsistent_audit_counts")
    return problems

def main():
    try:
        raw = sys.stdin.read(16385)
        if len(raw) > 16384:
            raise ValueError("oversized report")
        problems = evaluate(json.loads(raw))
    except (ValueError, OSError, RecursionError):
        problems = ["report_unavailable"]
    print(json.dumps({"status": "alert" if problems else "healthy",
                      "checks": problems}, sort_keys=True))
    return 2 if problems else 0

class HealthTests(unittest.TestCase):
    def healthy(self):
        return dict.fromkeys(COUNTS, 0) | dict.fromkeys(FLAGS, False) | {
            "session_policies": 3, "active_audit_triggers": 22}
    def test_healthy_and_no_activity(self):
        self.assertEqual(evaluate(self.healthy()), [])
    def test_all_required_fields_fail_closed(self):
        for key in COUNTS + FLAGS:
            h = self.healthy()
            del h[key]
            self.assertTrue(evaluate(h), key)
    def test_exposure_and_flag(self):
        for key in ZERO:
            self.assertTrue(evaluate(self.healthy() | {key: 1}))
        for key in FLAGS:
            self.assertTrue(evaluate(self.healthy() | {key: True}))
    def test_wrong_types_and_unknown_values(self):
        for value in (None, "0", False, -1, 0.0):
            self.assertTrue(evaluate(self.healthy() | {ZERO[0]: value}))
        self.assertTrue(evaluate(self.healthy() | {FLAGS[0]: 0}))
        self.assertTrue(evaluate([]))
    def test_policy_and_audit_drift(self):
        for change in ({"session_policies": 2}, {"active_audit_triggers": 21},
                       {"access_changes_last_24h": 1}):
            self.assertTrue(evaluate(self.healthy() | change))

if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        unittest.main(argv=[sys.argv[0]])
    else:
        sys.exit(main())
