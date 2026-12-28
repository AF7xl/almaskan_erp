"""Fail-closed M61 repair decisions and deterministic, QA-only replay."""
import argparse
import difflib
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess

from m58_quality_engine import MODULES, classify, issue_text

REPO = "AF7xl/almaskan_erp"
BRANCH = "refs/heads/qa/m61-controlled-maintenance"
FILE = "test/einvoice_practice_workspace_test.dart"
NAME = Path(FILE).name
OLD = b"find.text('Practice invoices')"
NEW = b"find.text('E-invoice dashboard')"
BEFORE = "1cb8b1bc02cec80960772da2a376685d6a295767cebaef55fd91785df31000aa"
AFTER = "0450f6d9e640907088d03723d204bb479b348749d9a4c3bd0e1108ce14574b80"
RECIPE = "historical-practice-dashboard-selector-v1"
SHA = re.compile(r"[0-9a-f]{40}")
HIGH_RISK = {"finance", "invoices", "commercial", "billing", "account", "einvoice"}
JOBS = {"m59-database", "m59-browser-journey", "m59-browser-components",
        "m60-provider-contracts", "m60-local-billing", "m60-multi-company", "report"}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def read_json(path):
    path = Path(path)
    if path.is_symlink() or not path.is_file() or path.stat().st_size > 2_000_000:
        raise ValueError("Evidence missing or oversized")
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("Invalid evidence object")
    return data


def route_m58(report, revision):
    """A sanitized summary is not authorization to edit a source file."""
    try:
        issue_text(report, revision, "1", "1")
        rows = report["modules"]
        if report.get("complete") is not True or len(rows) != len(MODULES):
            return "blocked"
        if any(r["status"] == "blocked" or r["skipped"] for r in rows):
            return "blocked"
        failed = [r for r in rows if r["status"] == "failed"]
        if not failed:
            return "no_action"
        if (len(failed) == 1 and failed[0]["module"] == "einvoice"
                and failed[0]["failed_files"] == [NAME]
                and failed[0]["failed"] == 1):
            return "reproduce_exact_recipe"
        if any(r["module"] in HIGH_RISK for r in failed):
            return "founder_and_technical_review"
        return "manual_investigation"
    except (ValueError, TypeError, KeyError, AttributeError):
        return "blocked"


def route_jobs(data, revision):
    if not SHA.fullmatch(revision):
        return "blocked"
    jobs = data.get("jobs")
    if not isinstance(jobs, list) or len(jobs) != len(JOBS):
        return "blocked"
    names = set()
    for j in jobs:
        if not isinstance(j, dict) or j.get("name") not in JOBS or j["name"] in names:
            return "blocked"
        names.add(j["name"])
        if j.get("head_sha") != revision or j.get("status") != "completed":
            return "blocked"
    if names != JOBS:
        return "blocked"
    statuses = {j["conclusion"] for j in jobs if "conclusion" in j}
    if not statuses or any(x not in {"success", "failure"} for x in statuses):
        return "blocked"
    return "no_action" if statuses == {"success"} else "founder_and_technical_review"


def exact_failure(output, code):
    """Inspect private synthetic protocol; never write or echo raw error text."""
    status, counts = classify(output, code, [NAME])
    if (status != "failed" or code == 0 or counts.get("failed") != 1
            or counts.get("skipped", 0) or counts.get("failed_files") != [NAME]):
        return False
    errors = []
    for line in output.splitlines():
        try:
            e = json.loads(line)
        except ValueError:
            continue
        if isinstance(e, dict) and e.get("type") == "error":
            errors.append(e.get("error", ""))
    return (len(errors) == 1 and isinstance(errors[0], str)
            and 'Found 0 widgets with text "Practice invoices"' in errors[0])


def repair(source, output, code):
    if digest(source) != BEFORE or source.count(OLD) != 2 or not exact_failure(output, code):
        raise ValueError("No exact approved recipe: manual review required")
    candidate = source.replace(OLD, NEW)
    if digest(candidate) != AFTER:
        raise ValueError("Candidate identity mismatch")
    return candidate


def run_test(root, chrome=False):
    args = ["flutter", "test", "--machine", "--no-pub"]
    if chrome:
        args += ["--platform", "chrome"]
    args += [FILE]
    result = subprocess.run(args, cwd=root, capture_output=True, text=True,
                            errors="replace", check=False, timeout=180)
    return result.stdout, result.returncode


def assert_green(output, code):
    state, counts = classify(output, code, [NAME])
    if state != "passed" or counts.get("passed") != 3:
        raise ValueError("Candidate regression failed or evidence incomplete")
    return counts["passed"]


def replay(root, output_dir, revision):
    """Restore an already-fixed historical failure only in an isolated CI checkout."""
    if (os.environ.get("INFIT_DISPOSABLE_QA") != "1"
            or os.environ.get("GITHUB_ACTIONS") != "true"
            or os.environ.get("GITHUB_REPOSITORY") != REPO
            or os.environ.get("GITHUB_REF") != BRANCH
            or os.environ.get("GITHUB_SHA") != revision or not SHA.fullmatch(revision)):
        raise ValueError("Disposable candidate CI only")
    path = root / FILE
    if path.is_symlink() or path.parent.is_symlink() or not path.is_file():
        raise ValueError("Unsafe source path")
    original = path.read_bytes()
    if digest(original) != AFTER or original.count(NEW) != 2:
        raise ValueError("Baseline moved; no replay")
    historical = original.replace(NEW, OLD)
    if digest(historical) != BEFORE:
        raise ValueError("Historical source mismatch")
    try:
        path.write_bytes(historical)
        broken_output, broken_code = run_test(root)
        fixed = repair(path.read_bytes(), broken_output, broken_code)
        path.write_bytes(fixed)
        native = assert_green(*run_test(root))
        chrome = assert_green(*run_test(root, chrome=True))
        if path.read_bytes() != original:
            raise ValueError("Unexpected residual source change")
    finally:
        path.write_bytes(original)
    output_dir.mkdir(parents=True, exist_ok=True)
    patch = "".join(difflib.unified_diff(historical.decode().splitlines(keepends=True),
                                        fixed.decode().splitlines(keepends=True),
                                        "a/" + FILE, "b/" + FILE))
    (output_dir / "historical-candidate.patch").write_text(patch, encoding="utf-8")
    report = {"schema": 1, "scope": "historical_qa_repair_replay",
              "revision": revision, "recipe": RECIPE, "path": FILE,
              "before_sha256": BEFORE, "after_sha256": AFTER,
              "detected": True, "repaired": True, "native_passed": native,
              "chrome_passed": chrome, "restored_checkout": True,
              "published_or_deployed": False}
    (output_dir / "repair.json").write_text(json.dumps(report, indent=2) + "\n")
    print("M61_REPAIR_REPLAY_PASS: exact test-only recipe; native and Chrome passed")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="action", required=True)
    p = sub.add_parser("replay")
    p.add_argument("--revision", required=True)
    p.add_argument("--output", type=Path, required=True)
    p = sub.add_parser("route")
    p.add_argument("--kind", choices=["m58", "jobs"], required=True)
    p.add_argument("--revision", required=True)
    p.add_argument("--input", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        if args.action == "replay":
            replay(Path.cwd(), args.output, args.revision)
        else:
            if not SHA.fullmatch(args.revision):
                raise ValueError("Invalid revision")
            data = read_json(args.input)
            decision = (route_m58(data, args.revision) if args.kind == "m58"
                        else route_jobs(data, args.revision))
            args.output.write_text(json.dumps({"schema": 1, "revision": args.revision,
                "scope": "read_only_ci_intake", "decision": decision,
                "repair_or_deployment_authorized": False}, indent=2) + "\n")
            print("M61_INTAKE:", decision)
    except (ValueError, OSError, TypeError, subprocess.TimeoutExpired):
        raise SystemExit("M61 blocked: evidence, source or verification rejected; no deployment")


if __name__ == "__main__":
    main()
