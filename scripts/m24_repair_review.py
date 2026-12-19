"""Classify PR diffs for maintenance routing. Not an approval/merge mechanism."""
import argparse
import re
import subprocess
from pathlib import Path

SHA = re.compile(r"^[0-9a-f]{40}$")
PRESENTATION = {"lib/erp_theme.dart", "lib/infit_brand.dart"}
PRESENTATION_TESTS = {"test/erp_theme_test.dart", "test/infit_brand_test.dart"}
LAB_FILES = {
    "lib/repair_lab.dart", "test/repair_lab_test.dart",
    "scripts/start_repair_test.ps1", "docs/repair_lab.md",
    ".github/workflows/repair-lab-validation.yml",
}


def classify(entries):
    """Entries: (status, path, additions, deletions). Unknown means review."""
    if any(path in LAB_FILES for _, path, _, _ in entries):
        return "blocked_lab", "Isolated exercise must not be merged into ERP"
    if not entries or len(entries) > 3:
        return "review_required", "Empty or broad change"
    total = 0
    for status, path, added, deleted in entries:
        if type(added) is not int or type(deleted) is not int or added < 0 or deleted < 0:
            return "review_required", "Unknown or binary diff"
        total += added + deleted
        if path in PRESENTATION and status == "M":
            continue
        if path in PRESENTATION_TESTS and status in {"A", "M"} and deleted == 0:
            continue
        return "review_required", "Outside the narrow presentation candidate scope"
    if total == 0 or total > 80:
        return "review_required", "Change size outside routine candidate limit"
    if not any(path in PRESENTATION for _, path, _, _ in entries):
        return "review_required", "No presentation source change"
    return "routine_candidate", "Small presentation candidate; CI and review still required"


def parse_diff(status_bytes, stats_bytes):
    status_fields = status_bytes.split(b"\0")
    stat_fields = stats_bytes.split(b"\0")
    if status_fields[-1] or stat_fields[-1] or (len(status_fields) - 1) % 2:
        raise ValueError("Malformed diff")
    statuses = {}
    for i in range(0, len(status_fields) - 1, 2):
        status, path = (x.decode("utf-8", "strict") for x in status_fields[i:i+2])
        if not path or path in statuses or not re.fullmatch(r"[AMDTUXB]", status):
            raise ValueError("Unrecognized diff entry")
        statuses[path] = status
    stats = {}
    for field in stat_fields[:-1]:
        cols = field.split(b"\t", 2)
        if len(cols) != 3:
            raise ValueError("Malformed statistics")
        a, d, raw_path = cols
        path = raw_path.decode("utf-8", "strict")
        if path in stats:
            raise ValueError("Duplicate diff entry")
        stats[path] = (int(a) if a.isdigit() else None, int(d) if d.isdigit() else None)
    if set(statuses) != set(stats):
        raise ValueError("Diff entries disagree")
    return [(status, path, *stats[path]) for path, status in statuses.items()]


def check(base, head, root):
    if not SHA.fullmatch(base) or not SHA.fullmatch(head):
        raise ValueError("Full Git revisions required")
    def diff(kind):
        return subprocess.check_output(
            ["git", "diff", "--no-ext-diff", "--no-renames", kind, "-z", base, head, "--"],
            cwd=root, timeout=20,
        )
    return classify(parse_diff(diff("--name-status"), diff("--numstat")))


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--base", required=True)
    args.add_argument("--head", required=True)
    options = args.parse_args()
    try:
        status, reason = check(options.base, options.head, Path(__file__).resolve().parent.parent)
    except (ValueError, OSError, subprocess.SubprocessError):
        status, reason = "review_required", "Unable to verify complete diff"
    print(f"Maintenance routing: {status}. {reason}.")
    print("No merge, deployment or approval granted by this check.")
    return 1 if status == "blocked_lab" else 0


if __name__ == "__main__":
    raise SystemExit(main())
