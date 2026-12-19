import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from m25_build_staging import staging_defines, RESERVED_REFS
from m25_prepare_web_release import prepare
from m25_verify_web_release import verify

COMMIT = "a" * 40
GOOD = {
    "INFIT_STAGING_REF": "s" * 20,
    "INFIT_PRODUCTION_REF": "p" * 20,
    "INFIT_STAGING_PUBLIC_KEY": "sb_publishable_" + "x" * 24,
}


class StagingBuildTests(unittest.TestCase):
    def test_exact_staging_flags_and_no_operator_or_test_mode(self):
        result = staging_defines(GOOD, COMMIT)
        self.assertIn("--dart-define=ERP_ENV=staging", result)
        self.assertIn("--dart-define=ERP_PROJECT_REF=" + "s" * 20, result)
        self.assertIn("--dart-define=ERP_BACKEND_URL=https://" + "s" * 20 + ".supabase.co", result)
        self.assertIn("--dart-define=ERP_OPERATOR_CONSOLE=false", result)
        self.assertIn("--dart-define=ERP_SENTRY_TEST=false", result)
        self.assertIn("--dart-define=ERP_REPAIR_LAB=false", result)
        self.assertIn("--dart-define=ERP_RELEASE=infitbooks@" + "a" * 12, result)

    def test_refuses_missing_invalid_or_shared_project(self):
        for patch in [
            {"INFIT_STAGING_REF": ""},
            {"INFIT_PRODUCTION_REF": ""},
            {"INFIT_STAGING_REF": "p" * 20},
            {"INFIT_STAGING_REF": "https://example.com"},
            *({"INFIT_STAGING_REF": ref} for ref in RESERVED_REFS),
            *({"INFIT_PRODUCTION_REF": ref} for ref in RESERVED_REFS),
        ]:
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                staging_defines({**GOOD, **patch}, COMMIT)

    def test_refuses_backend_secrets_and_command_like_values(self):
        for key in ["", "sb_secret_" + "x" * 40, "service_role.jwt.secret", "sb_publishable_" + "x" * 24 + "&"]:
            with self.subTest(key=key), self.assertRaises(ValueError):
                staging_defines({**GOOD, "INFIT_STAGING_PUBLIC_KEY": key}, COMMIT)

    def test_monitoring_is_optional_and_only_public_dsn(self):
        self.assertFalse(any("SENTRY_DSN=" in x for x in staging_defines(GOOD, COMMIT)))
        dsn = "https://" + "a" * 32 + "@o123.ingest.de.sentry.io/456"
        self.assertIn("--dart-define=SENTRY_DSN=" + dsn,
                      staging_defines({**GOOD, "INFIT_STAGING_SENTRY_DSN": dsn}, COMMIT))
        with self.assertRaises(ValueError):
            staging_defines({**GOOD, "INFIT_STAGING_SENTRY_DSN": "secret-token"}, COMMIT)

    def test_only_exact_revision(self):
        with self.assertRaises(ValueError):
            staging_defines(GOOD, "main")

    def test_package_integrity_and_restore_fixture(self):
        # Local fictional bytes only; no hosting or database involved.
        with TemporaryDirectory() as directory:
            root = Path(directory)
            for name in ('index.html', 'main.dart.js', 'flutter_bootstrap.js'):
                (root / name).write_bytes(b'fictional fixture')
            original = prepare(root, 'staging', COMMIT)
            self.assertEqual(verify(root, 'staging', COMMIT), original)
            with self.assertRaises(ValueError):
                verify(root, 'production', COMMIT)
            with self.assertRaises(ValueError):
                verify(root, 'staging', 'b' * 40)
            script = root / 'main.dart.js'
            saved = script.read_bytes()
            script.write_bytes(b'changed fixture')
            with self.assertRaises(ValueError):
                verify(root, 'staging', COMMIT)
            script.write_bytes(saved)
            self.assertEqual(verify(root, 'staging', COMMIT), original)
            extra = root / 'unreviewed.js'
            extra.write_bytes(b'new file')
            with self.assertRaises(ValueError):
                verify(root, 'staging', COMMIT)
            extra.unlink()
            self.assertEqual(verify(root, 'staging', COMMIT), original)


if __name__ == "__main__":
    unittest.main()
