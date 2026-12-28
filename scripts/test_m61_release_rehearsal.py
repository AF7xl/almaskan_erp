from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from m61_release_rehearsal import (GOOD, BAD, NEXT, CHECKS, LocalRelease,
                                   approval, bundle, rehearsal, validate_repair_evidence)
from m61_controlled_repair import RECIPE, FILE, BEFORE, AFTER


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        bundle(self.root, GOOD)
        bundle(self.root, BAD, healthy=False)
        bundle(self.root, NEXT)
        self.store = LocalRelease(self.root, GOOD)
        self.checks = dict.fromkeys(CHECKS,"passed")

    def test_unapproved_candidate_denied(self):
        with self.assertRaises(ValueError):
            self.store.promote(NEXT,{**approval(self.store,NEXT),"approved":False},self.checks)
        self.assertEqual(self.store.active(),GOOD)

    def test_live_target_denied(self):
        with self.assertRaises(ValueError):
            self.store.promote(NEXT,{**approval(self.store,NEXT),"target":"production"},self.checks)
        self.assertEqual(self.store.active(),GOOD)

    def test_missing_or_failed_checks_denied(self):
        for checks in ({}, {**self.checks,"smoke_preflight":"failed"}):
            with self.subTest(checks=checks), self.assertRaises(ValueError):
                self.store.promote(NEXT,approval(self.store,NEXT),checks)
        self.assertEqual(self.store.active(),GOOD)

    def test_wrong_revision_or_digest_denied(self):
        for token in (approval(self.store,BAD),{**approval(self.store,NEXT),"digest":"0"*64}):
            with self.assertRaises(ValueError):
                self.store.promote(NEXT,token,self.checks)
        self.assertEqual(self.store.active(),GOOD)

    def test_tamper_denied(self):
        token=approval(self.store,NEXT)
        (self.root/NEXT/"main.dart.js").write_text("tampered")
        with self.assertRaises(ValueError):
            self.store.promote(NEXT,token,self.checks)
        self.assertEqual(self.store.active(),GOOD)

    def test_corrupt_baseline_denied(self):
        token=approval(self.store,NEXT)
        (self.root/GOOD/"index.html").write_text("corrupt")
        with self.assertRaises(ValueError):
            self.store.promote(NEXT,token,self.checks)
        self.assertEqual(self.store.active(),GOOD)

    def test_rollback_restores_verified_identity(self):
        self.assertEqual(self.store.promote(BAD,approval(self.store,BAD),self.checks),"rolled_back")
        self.assertEqual(self.store.active(),GOOD)
        self.assertTrue(self.store.smoke(GOOD))

    def test_good_promotion(self):
        self.assertEqual(self.store.promote(NEXT,approval(self.store,NEXT),self.checks),"promoted")
        self.assertTrue(self.store.smoke(NEXT))

    def test_smoke_exception_rolls_back(self):
        with patch.object(self.store,"smoke",side_effect=[True,OSError("local test"),True]):
            self.assertEqual(self.store.promote(NEXT,approval(self.store,NEXT),self.checks),"rolled_back")
        self.assertEqual(self.store.active(),GOOD)

    def test_release_requires_matching_repair_evidence(self):
        report={"schema":1,"scope":"historical_qa_repair_replay",
                "revision":GOOD,"recipe":RECIPE,"path":FILE,
                "before_sha256":BEFORE,"after_sha256":AFTER,"detected":True,
                "repaired":True,"native_passed":3,"chrome_passed":3,
                "restored_checkout":True,"published_or_deployed":False}
        validate_repair_evidence(report,GOOD)
        for invalid in ({**report,"chrome_passed":0},{**report,"revision":NEXT},
                        {**report,"repaired":1}):
            with self.assertRaises(ValueError):
                validate_repair_evidence(invalid,GOOD)

    def test_rehearsal_boundaries(self):
        r=rehearsal()
        self.assertTrue(r["unhealthy_promotion_rolled_back"])
        self.assertFalse(r["hosted_deployment"])
        self.assertFalse(r["database_changes"])


if __name__ == "__main__":
    unittest.main()
