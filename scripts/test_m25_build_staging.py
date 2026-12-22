import unittest
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory
from m25_build_staging import staging_defines, RESERVED_REFS, EXISTING_STAGING, assert_clean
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
        self.assertIn("--dart-define=ERP_FOUNDER_PREVIEW=false", result)
        self.assertIn("--dart-define=ERP_SENTRY_TEST=false", result)
        self.assertIn("--dart-define=ERP_REPAIR_LAB=false", result)
        self.assertIn("--dart-define=ERP_RELEASE=infitbooks@" + "a" * 40, result)

    def test_operator_bundle_uses_only_approved_staging_backend(self):
        defs = staging_defines(GOOD, COMMIT, operator=True)
        self.assertIn("--dart-define=ERP_OPERATOR_CONSOLE=true", defs)
        self.assertIn("--dart-define=ERP_FOUNDER_PREVIEW=true", defs)
        self.assertIn("--dart-define=ERP_ENV=staging", defs)
        self.assertIn("--dart-define=ERP_BACKEND_URL=https://" + "s" * 20 + ".supabase.co", defs)
        self.assertIn("--dart-define=ERP_RELEASE=infitbooks@" + COMMIT, defs)
        reused = {**GOOD, "INFIT_STAGING_REF": EXISTING_STAGING,
                  "INFIT_PRODUCTION_REF": "", "INFIT_EXISTING_STAGING_APPROVED": "true"}
        defs = staging_defines(reused, COMMIT, operator=True)
        self.assertIn("--dart-define=ERP_COMMERCIAL_REGISTRATION=false", defs)
        self.assertIn("--dart-define=ERP_OPERATOR_CONSOLE=true", defs)
        self.assertIn("--dart-define=ERP_FOUNDER_PREVIEW=true", defs)
        with self.assertRaises(ValueError):
            staging_defines(GOOD, COMMIT, operator="true")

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

    def test_explicit_existing_staging_without_provisioning_production(self):
        env = {**GOOD, 'INFIT_STAGING_REF': EXISTING_STAGING,
               'INFIT_PRODUCTION_REF': '', 'INFIT_EXISTING_STAGING_APPROVED': 'true'}
        defs = staging_defines(env, COMMIT)
        self.assertIn('--dart-define=ERP_COMMERCIAL_REGISTRATION=false', defs)
        self.assertIn('--dart-define=ERP_EXISTING_STAGING_APPROVED=true', defs)
        self.assertIn('--dart-define=ERP_OTHER_HOSTED_REF=', defs)
        self.assertIn('--dart-define=ERP_ENV=staging', defs)
        for change in [
            {'INFIT_EXISTING_STAGING_APPROVED': ''},
            {'INFIT_EXISTING_STAGING_APPROVED': 'yes'},
            {'INFIT_STAGING_REF': GOOD['INFIT_STAGING_REF']},
            {'INFIT_PRODUCTION_REF': EXISTING_STAGING},
            {'INFIT_STAGING_REF': next(r for r in RESERVED_REFS if r != EXISTING_STAGING)},
        ]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                staging_defines({**env, **change}, COMMIT)

    def test_private_signup_requires_explicit_existing_staging_approval(self):
        env = {**GOOD, "INFIT_STAGING_REF": EXISTING_STAGING,
               "INFIT_PRODUCTION_REF": "", "INFIT_EXISTING_STAGING_APPROVED": "true",
               "INFIT_STAGING_SIGNUP_APPROVED": "true"}
        for operator in [False, True]:
            defs = staging_defines(env, COMMIT, operator=operator)
            self.assertIn("--dart-define=ERP_COMMERCIAL_REGISTRATION=true", defs)
            self.assertIn("--dart-define=ERP_STAGING_SIGNUP_APPROVED=true", defs)
        for invalid in [
            {**GOOD, "INFIT_STAGING_SIGNUP_APPROVED": "true"},
            {**env, "INFIT_EXISTING_STAGING_APPROVED": ""},
            {**env, "INFIT_STAGING_SIGNUP_APPROVED": "yes"},
            {**env, "INFIT_PRODUCTION_REF": EXISTING_STAGING},
        ]:
            with self.assertRaises(ValueError):
                staging_defines(invalid, COMMIT)

    def test_only_post_flutter_unstaged_windows_generated_changes_allowed(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            def git(*args):
                return subprocess.check_output(['git', *args], cwd=root, stderr=subprocess.DEVNULL).decode().strip()
            git('init', '-q')
            git('config', 'user.name', 'Fixture')
            git('config', 'user.email', 'fixture@example.invalid')
            generated = root / 'windows/flutter'
            generated.mkdir(parents=True)
            plugin = generated / 'generated_plugin_registrant.cc'
            header = generated / 'generated_plugin_registrant.h'
            cmake = generated / 'generated_plugins.cmake'
            lock = root / 'pubspec.lock'
            for file in (plugin, header, cmake, lock):
                file.write_text('original\n')
            git('add', '.')
            git('commit', '-qm', 'fixture')
            revision = git('rev-parse', 'HEAD')
            assert_clean(root, revision)
            plugin.write_text('generated\n')
            header.write_text('generated\n')
            cmake.write_text('generated\n')
            with self.assertRaises(ValueError):
                assert_clean(root, revision)
            assert_clean(root, revision, after_flutter=True)
            lock.write_text('unexpected\n')
            with self.assertRaises(ValueError):
                assert_clean(root, revision, after_flutter=True)
            lock.write_text('original\n')
            git('add', str(plugin.relative_to(root)))
            with self.assertRaises(ValueError):
                assert_clean(root, revision, after_flutter=True)
            git('reset', '-q', 'HEAD', '--', str(plugin.relative_to(root)))
            assert_clean(root, revision, after_flutter=True)
            (generated / 'extra.cc').write_text('unexpected\n')
            with self.assertRaises(ValueError):
                assert_clean(root, revision, after_flutter=True)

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
