import unittest
from m32_mailpit_signup import signup_hash, wait_for_signup_hash

API = "http://127.0.0.1:54321"
TOKEN = "pk_" + "a" * 64

def link(base=API, kind="signup", token=TOKEN):
    return f'<a href="{base}/auth/v1/verify?token={token}&amp;type={kind}">Confirm</a>'

class SignupLinkTests(unittest.TestCase):
    def test_valid(self):
        self.assertEqual(signup_hash(link(), API), TOKEN)

    def test_duplicate_identical(self):
        self.assertEqual(signup_hash(link() * 2, API), TOKEN)

    def test_conflicting_tokens(self):
        with self.assertRaises(ValueError):
            signup_hash(link() + link(token="b" * 64), API)

    def test_hosted_or_wrong_kind(self):
        for html in (link("https://example.com"), link(kind="invite"),
                     link("http://localhost:54321@evil.example"), link(token="too-short")):
            with self.subTest(html=html), self.assertRaises(ValueError):
                signup_hash(html, API)
        with self.assertRaises(ValueError):
            signup_hash(link(), "https://example.com")

    def test_non_synthetic_address_denied_without_network(self):
        with self.assertRaises(ValueError):
            wait_for_signup_hash("customer@example.org", API)

if __name__ == "__main__":
    unittest.main()
