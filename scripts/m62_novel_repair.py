"""Novel defect diagnosis and constrained candidate generation; no deployment."""
import argparse
import hashlib
import json
import re
from pathlib import Path
from decimal import Decimal

THEME = "lib/erp_theme.dart"
SHA = re.compile(r"[0-9a-f]{40}")
# General safety invariants, not bug signatures or a list of bad values.
BOUNDS = {"radius": (8, 16), "sidebarWidth": (220, 280),
          "railWidth": (64, 88), "pageWidth": (1200, 1920)}
LINE = r"(?m)^  static const {name} = (-?[0-9]{{1,7}}\.0);$"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def values(source):
    result = {}
    for name in BOUNDS:
        matches = list(re.finditer(LINE.format(name=name), source))
        if len(matches) != 1:
            raise ValueError("Unexpected theme structure")
        result[name] = Decimal(matches[0][1])
    return result


def violations(source):
    return [name for name, value in values(source).items()
            if not BOUNDS[name][0] <= value <= BOUNDS[name][1]]


def generate(source):
    """Solve one violated invariant by minimum change; no stored replacement."""
    bad = violations(source)
    if len(bad) != 1:
        raise ValueError("Expected exactly one independently reproduced invariant failure")
    name = bad[0]
    low, high = BOUNDS[name]
    value = max(low, min(high, values(source)[name]))
    result = re.sub(LINE.format(name=name), f"  static const {name} = {value:.1f};", source)
    if violations(result):
        raise ValueError("Candidate still violates invariant")
    return result, name


def assess(before, after, paths):
    """A model-generated proposal is untrusted. Only one literal can change."""
    if paths != [THEME]:
        return "founder_and_technical_review"
    try:
        bad = violations(before)
        if len(bad) != 1 or violations(after):
            return "manual_review"
        name = bad[0]
        if re.sub(LINE.format(name=name), f"  static const {name} = {values(after)[name]:.1f};", before) != after:
            return "founder_and_technical_review"
        return "candidate_retest_required"
    except (ValueError, ArithmeticError, TypeError):
        return "manual_review"


def route_pr(pr, files, current_sha):
    """Route real GitHub proposal metadata; never approve or execute PR code."""
    if (not isinstance(pr, dict) or not SHA.fullmatch(current_sha)
        or pr.get("state") != "open" or pr.get("draft") is not False
        or pr.get("base", {}).get("ref") != "main"
        or pr.get("base", {}).get("sha") != current_sha
        or (pr.get("base", {}).get("repo") or {}).get("full_name") != "AF7xl/almaskan_erp"
        or (pr.get("head", {}).get("repo") or {}).get("full_name") != "AF7xl/almaskan_erp"
        or not SHA.fullmatch(pr.get("head", {}).get("sha", ""))):
        return "blocked"
    if not isinstance(files, list) or len(files) != pr.get("changed_files") or not files:
        return "blocked"
    if len(files) == 1 and files[0].get("filename") == THEME and files[0].get("status") == "modified":
        return "inspect_exact_candidate"
    return "founder_and_technical_review"


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--before", type=Path, required=True)
    p.add_argument("--after", type=Path, required=True)
    p.add_argument("--report", type=Path, required=True)
    a = p.parse_args()
    before = a.before.read_text()
    after, diagnosis = generate(before)
    if assess(before, after, [THEME]) != "candidate_retest_required":
        raise SystemExit("Candidate blocked")
    a.after.write_text(after)
    a.report.write_text(json.dumps({"scope":"synthetic_qa","diagnosis":diagnosis,
        "before_sha256":digest(before.encode()),"after_sha256":digest(after.encode()),
        "decision":"candidate_retest_required"}, sort_keys=True))
    print("M62_NOVEL_CANDIDATE_GENERATED")

if __name__ == "__main__":
    main()
