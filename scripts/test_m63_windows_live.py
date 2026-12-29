import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

from m63_windows_live import credential_input, WindowsTransport, CONFIRM
from m63_cloudflare_staging import ORIGIN


class WindowsTests(unittest.TestCase):
    def valid(self):
        return {"confirmation":CONFIRM,"pages":"test-pages","id":"a"*32+".access","secret":"test-secret"}

    def test_valid_envelope(self):
        self.assertEqual(credential_input(io.StringIO(json.dumps(self.valid()))),
                         ("test-pages","a"*32+".access","test-secret"))

    def test_invalid_confirmation_or_credential(self):
        for key,value in (("confirmation","yes"),("id","internal-uuid"),("secret","abc\n123"),("pages","")):
            with self.subTest(key=key):
                with self.assertRaises(ValueError):
                    credential_input(io.StringIO(json.dumps({**self.valid(),key:value})))

    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        files=[Path(tmp.name)/n for n in ("wrangler.cmd","powershell.exe","worker.ps1")]
        for f in files: f.touch()
        self.t=WindowsTransport("a"*32,"test-pages","a"*32+".access","test-secret",*files)

    def child(self,status=200,digest="a"*64,location=None,code=0):
        return SimpleNamespace(returncode=code,stdout=json.dumps(dict(status=status,digest=digest,location=location)))

    @patch("m63_windows_live.subprocess.run")
    def test_authenticated_probe_credentials_only_in_private_input(self, run):
        run.return_value=self.child()
        self.assertEqual(self.t.fetch(ORIGIN,"/",True),(200,None,"a"*64))
        args,kw=run.call_args
        self.assertNotIn("test-secret",str(args))
        self.assertNotIn("test-pages",str(kw))
        self.assertEqual(json.loads(kw["input"])["secret"],"test-secret")
        self.assertTrue(kw["capture_output"])

    @patch("m63_windows_live.subprocess.run")
    def test_anonymous_probe_has_no_credentials(self, run):
        run.return_value=self.child(403,None)
        self.assertEqual(self.t.fetch(ORIGIN,"/",False),(403,None,None))
        self.assertEqual(set(json.loads(run.call_args.kwargs["input"])),{"origin","path","authenticated"})

    @patch("m63_windows_live.subprocess.run")
    def test_foreign_origin_and_path_rejected_before_child(self, run):
        for origin,path in (("https://example.com","/"),(ORIGIN,"/../private"),(ORIGIN,"//example.org")):
            with self.assertRaises(ValueError): self.t.fetch(origin,path,True)
        run.assert_not_called()

    @patch("m63_windows_live.subprocess.run")
    def test_invalid_output_fails_closed(self, run):
        for result in (self.child(200,None),self.child(403,"a"*64),self.child(code=1),self.child(200,"a"*64,"https://example.org")):
            run.return_value=result
            with self.assertRaises(ValueError): self.t.fetch(ORIGIN,"/",True)

if __name__ == "__main__": unittest.main()
