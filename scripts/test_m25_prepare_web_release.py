import json
import tempfile
import unittest
from pathlib import Path
from m25_prepare_web_release import prepare
from m25_verify_web_release import verify

class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.root=Path(self.temp.name)
        for name in ("index.html","flutter_bootstrap.js","main.dart.js"):
            (self.root/name).write_text("synthetic fixture",encoding="utf-8")
    def tearDown(self):
        self.temp.cleanup()
    def test_manifest_and_headers(self):
        report=prepare(self.root,"staging","a"*40)
        self.assertEqual(report["target"],"staging")
        self.assertEqual(len(report["files"]),4)
        self.assertIn("X-Frame-Options: DENY",(self.root/"_headers").read_text())
        self.assertIn("/erp-release.json\n  Cache-Control: no-cache, must-revalidate",(self.root/"_headers").read_text())
        self.assertEqual(json.loads((self.root/"erp-release.json").read_text()),report)
        self.assertEqual(prepare(self.root,"staging","a"*40),report)
    def test_separate_staging_operator_manifest(self):
        prepare(self.root, "staging-operator", "a"*40)
        self.assertEqual(verify(self.root,"staging-operator","a"*40)["target"],"staging-operator")
        for target in ("staging","operator","production","demo"):
            with self.assertRaises(ValueError):
                verify(self.root,target,"a"*40)
    def test_rejects_incomplete_or_ambiguous_release(self):
        for target,commit in [("internal","a"*40),("production","main")]:
            with self.assertRaises(ValueError):prepare(self.root,target,commit)
        (self.root/"index.html").unlink()
        with self.assertRaises(ValueError):prepare(self.root,"production","a"*40)
    def test_rejects_sensitive_files(self):
        for name in (".env","private.pem","database.sql","main.dart.js.map","_worker.js"):
            p=self.root/name
            p.write_text("synthetic")
            with self.assertRaises(ValueError):prepare(self.root,"demo","a"*40)
            p.unlink()
    def test_generated_flutter_metadata_removed(self):
        (self.root/"canvaskit").mkdir()
        (self.root/"canvaskit"/"canvaskit.js.map").write_text("fixture")
        (self.root/".last_build_id").write_text("fixture")
        report=prepare(self.root,"demo","a"*40)
        self.assertNotIn("canvaskit/canvaskit.js.map",report["files"])
        self.assertFalse((self.root/".last_build_id").exists())
        verify(self.root,"demo","a"*40)
    def test_promotion_and_rollback_integrity(self):
        prepare(self.root,"production","a"*40)
        self.assertEqual(verify(self.root,"production","a"*40)["commit"],"a"*40)
        for target,commit in [("staging","a"*40),("production","b"*40)]:
            with self.assertRaises(ValueError):verify(self.root,target,commit)
        extra=self.root/"unexpected.txt"
        extra.write_text("unexpected")
        with self.assertRaises(ValueError):verify(self.root,"production","a"*40)
        extra.unlink()
        (self.root/"main.dart.js").write_text("tampered")
        with self.assertRaises(ValueError):verify(self.root,"production","a"*40)
if __name__=="__main__":unittest.main()
