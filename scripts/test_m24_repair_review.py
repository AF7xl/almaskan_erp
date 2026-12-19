import subprocess
import tempfile
import unittest
from pathlib import Path
from m24_repair_review import check, classify, parse_diff

class RepairReviewTests(unittest.TestCase):
    def test_narrow_theme_candidate(self):
        self.assertEqual(classify([("M", "lib/erp_theme.dart", 3, 2)])[0], "routine_candidate")
        self.assertEqual(classify([("M", "lib/infit_brand.dart", 1, 1),
                                   ("A", "test/infit_brand_test.dart", 8, 0)])[0],
                         "routine_candidate")

    def test_sensitive_unknown_and_config_changes_require_review(self):
        for path in ["lib/save_commercial_document.dart", "lib/invoices_workspace.dart",
                     "supabase/migrations/example.sql", "pubspec.lock",
                     ".github/workflows/erp-validation.yml", "lib/new_widget.dart"]:
            with self.subTest(path=path):
                self.assertEqual(classify([("M", path, 1, 0)])[0], "review_required")

    def test_mixed_scope_never_routine(self):
        self.assertEqual(classify([("M", "lib/erp_theme.dart", 1, 0),
                                   ("M", "lib/incident_monitor.dart", 1, 0)])[0],
                         "review_required")

    def test_no_weakening_tests_or_deletions_or_large_changes(self):
        for entries in [
            [("M", "lib/erp_theme.dart", 81, 0)],
            [("D", "lib/erp_theme.dart", 0, 1)],
            [("M", "lib/erp_theme.dart", None, None)],
            [("M", "lib/erp_theme.dart", 1, 0), ("M", "test/erp_theme_test.dart", 1, 1)],
            [("M", "test/erp_theme_test.dart", 1, 0)],
            [],
        ]:
            self.assertEqual(classify(entries)[0], "review_required")

    def test_lab_is_blocked(self):
        self.assertEqual(classify([("A", "lib/repair_lab.dart", 1, 0)])[0], "blocked_lab")

    def test_parse_nul_delimited_git_output(self):
        entries = parse_diff(b"M\0lib/erp_theme.dart\0",
                             b"3\t2\tlib/erp_theme.dart\0")
        self.assertEqual(entries, [("M", "lib/erp_theme.dart", 3, 2)])
        with self.assertRaises(ValueError):
            parse_diff(b"M\0lib/a.dart\0", b"1\t0\tlib/b.dart\0")
        with self.assertRaises(ValueError):
            parse_diff(b"R100\0lib/a.dart\0lib/b.dart\0", b"1\t0\tlib/b.dart\0")

    def test_actual_git_diff_and_lab_block(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            def git(*args):
                return subprocess.check_output(["git", *args], cwd=root, text=True).strip()
            git("init", "-q")
            git("config", "user.name", "Synthetic fixture")
            git("config", "user.email", "fixture@example.invalid")
            (root / "lib").mkdir()
            theme = root / "lib/erp_theme.dart"
            theme.write_text("a\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-qm", "base")
            base = git("rev-parse", "HEAD")
            theme.write_text("b\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-qm", "minor")
            self.assertEqual(check(base, git("rev-parse", "HEAD"), root)[0],
                             "routine_candidate")
            (root / "lib/repair_lab.dart").write_text("test\n", encoding="utf-8")
            git("add", ".")
            git("commit", "-qm", "lab")
            self.assertEqual(check(base, git("rev-parse", "HEAD"), root)[0],
                             "blocked_lab")


if __name__ == "__main__":
    unittest.main()
