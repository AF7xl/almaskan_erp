import unittest
from m41_local_signup_config import transform

BASE = '''project_id = "almaskan_erp_local"
[api]
port = 54321
[db]
port = 54322
[auth]
site_url = "http://localhost:3000"
enable_signup = false
'''

class LocalSignupConfigTests(unittest.TestCase):
    def test_roundtrip(self):
        enabled = transform(BASE, "enable")
        self.assertIn("enable_confirmations = true", enabled)
        self.assertIn("http://127.0.0.1:3003", enabled)
        self.assertEqual(transform(enabled, "enable"), enabled)
        self.assertEqual(transform(enabled, "restore"), BASE)
        self.assertEqual(transform(BASE, "restore"), BASE)

    def test_wrong_project_or_ports_refused(self):
        for changed in [BASE.replace("almaskan_erp_local", "other"),
                        BASE.replace("54321", "9999"),
                        BASE.replace("http://localhost:3000", "https://example.com"),
                        BASE + "[auth.email]\nenable_confirmations = false\n"]:
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                transform(changed, "enable")

    def test_modified_confirmation_cannot_restore(self):
        enabled = transform(BASE, "enable").replace("enable_confirmations = true", "enable_confirmations = false")
        with self.assertRaises(ValueError):
            transform(enabled, "restore")

if __name__ == "__main__":
    unittest.main()
