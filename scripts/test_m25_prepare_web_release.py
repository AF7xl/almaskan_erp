import json
import tempfile
import unittest
from pathlib import Path
from m25_prepare_web_release import prepare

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
        self.assertEqual(json.loads((self.root/"erp-release.json").read_text()),report)
        self.assertEqual(prepare(self.root,"staging","a"*40),report)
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
if __name__=="__main__":unittest.main()
