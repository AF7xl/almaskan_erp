import unittest
import urllib.parse
from wafeq_sandbox_oauth import authorization_url, parse_callback, challenge, CALLBACK, AUTHORIZE

class SandboxOAuthTests(unittest.TestCase):
    def test_pkce_rfc_example(self):
        self.assertEqual(challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")

    def test_url_sandbox_and_minimum_scope(self):
        url = urllib.parse.urlsplit(authorization_url("ocl_test", "state", "verifier", "test-id"))
        self.assertEqual(url.scheme + "://" + url.netloc + url.path, AUTHORIZE)
        q = urllib.parse.parse_qs(url.query)
        self.assertEqual(q["redirect_uri"], [CALLBACK])
        self.assertEqual(q["scope"], ["invoices:read"])
        self.assertEqual(q["code_challenge_method"], ["S256"])
        self.assertNotIn("client_secret", q)
        self.assertNotIn("code_verifier", q)

    def test_callback_rejects_wrong_state_and_duplicates(self):
        self.assertIsNone(parse_callback("/wafeq/callback?state=wrong&code=x", "right"))
        self.assertIsNone(parse_callback("/wafeq/callback?state=right&state=right&code=x", "right"))
        self.assertIsNone(parse_callback("/wafeq/callback?state=right&code=x&code=y", "right"))
        self.assertIsNone(parse_callback("/other?state=right&code=x", "right"))
        self.assertIsNone(parse_callback("/wafeq/callback?state=right&code=", "right"))
        self.assertEqual(parse_callback("/wafeq/callback?state=right&code=x", "right"), ("code", "x"))
        self.assertEqual(parse_callback("/wafeq/callback?state=right&error=access_denied", "right"), ("denied", ""))

if __name__ == "__main__":
    unittest.main()
