"""M58: local, credential-free Flutter quality suite and sanitized evidence.
No customer data, live calls, repair, merge or deployment. Standard library only.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys

MODULES = ("account", "commercial", "invoices", "finance", "einvoice",
           "billing", "records", "presentation", "maintenance", "foundation")
SHA = re.compile(r"[0-9a-f]{40}")
TEST = re.compile(r"[a-z0-9_]+_test\.dart")
FAIL_STATES = {"failed", "blocked"}


def inventory(root):
    manifest = json.loads((root / "scripts/m58_quality_manifest.json").read_text())
    groups = manifest["groups"]
    if manifest["schema"] != 1 or set(groups) != set(MODULES):
        raise ValueError("Invalid module inventory")
    files = [f for name in MODULES for f in groups[name]]
    if (any(not groups[name] for name in MODULES) or
            any(not isinstance(f, str) or not TEST.fullmatch(f) for f in files)
            or len(files) != len(set(files))):
        raise ValueError("Invalid or duplicate quality test files")
    actual = {p.name for p in (root / "test").glob("*_test.dart")}
    if set(files) != actual:
        raise ValueError("Test inventory drift: classify added or removed tests")
    if any(p.parent != root / "test" for p in (root / "test").rglob("*_test.dart")):
        raise ValueError("Nested test inventory requires explicit support")
    return groups


def classify(output, code, allowed_files=()):
    """Consume only test protocol status, not test names, errors or logs."""
    counts = Counter()
    done = []
    seen = set()
    suites, tests, failed_files = {}, {}, set()
    covered, skipped_files, locations = set(), set(), set()
    test_lines = {}
    for line in output.splitlines():
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if not isinstance(event, dict):
            continue
        if event.get("type") == "suite":
            suite = event.get("suite")
            if isinstance(suite, dict) and type(suite.get("id")) is int and isinstance(suite.get("path"), str):
                name = suite["path"].rsplit("/", 1)[-1]
                if name in allowed_files:
                    suites[suite["id"]] = name
        elif event.get("type") == "testStart":
            test = event.get("test")
            if isinstance(test, dict) and type(test.get("id")) is int and type(test.get("suiteID")) is int:
                tests[test["id"]] = test["suiteID"]
                if type(test.get("line")) is int and 0 < test["line"] <= 100000:
                    test_lines[test["id"]] = test["line"]
        elif event.get("type") == "error":
            # Only source locations in inventory-approved synthetic test files.
            trace = " ".join(v for v in (event.get("stackTrace"),event.get("error")) if isinstance(v,str))
            if trace:
                for name, line in re.findall(r"(?:^|[/\\\s])test[/\\]([a-z0-9_]+_test\.dart)[:\s]+(\d{1,6})(?::\d+)?", trace):
                    if name in allowed_files and 0 < int(line) <= 100000:
                        locations.add(f"{name}:{line}")
        elif event.get("type") == "testDone":
            if event.get("hidden") is True:
                continue
            ident = event.get("testID")
            if type(ident) is not int or ident in seen:
                return "blocked", dict(counts)
            seen.add(ident)
            file = suites.get(tests.get(ident))
            if file:
                covered.add(file)
            if event.get("skipped") is True:
                if file:
                    skipped_files.add(file)
                counts["skipped"] += 1
            elif event.get("result") in ("failure", "error"):
                counts["failed"] += 1
                file = suites.get(tests.get(ident))
                if file:
                    failed_files.add(file)
                    if ident in test_lines:
                        locations.add(f"{file}:{test_lines[ident]}")
            elif event.get("result") == "success":
                counts["passed"] += 1
            else:
                return "blocked", dict(counts)
        elif event.get("type") == "done":
            done.append(event.get("success"))
    if counts["failed"]:
        return "failed", {**counts, **({"failed_files": sorted(failed_files)} if failed_files else {}),
                          **({"locations": sorted(locations)} if locations else {})}
    if code != 0 or done != [True] or counts["passed"] == 0:
        return "blocked", dict(counts)
    if counts["skipped"] or set(allowed_files) - covered:
        return "blocked", {**counts, **({"skipped_files":sorted(skipped_files)} if skipped_files else {}),
                           **({"missing_files":sorted(set(allowed_files)-covered)} if set(allowed_files)-covered else {})}
    return "passed", dict(counts)


def run_group(root, files, module=None):
    if module == "billing":
        # Ordinary subscription display must still be tested without staging checkout.
        staged = [f for f in files if f == "m56_subscription_management_test.dart"]
        ordinary = [f for f in files if f not in staged]
        results = [run_group(root, subset, profile) for subset, profile in
                   ((ordinary,None),(staged,"billing-staged")) if subset]
        combined = Counter()
        refs = {key:set() for key in ("failed_files","skipped_files","missing_files","locations")}
        for _, counts in results:
            for key,value in counts.items():
                if key in refs:
                    refs[key].update(value)
                else:
                    combined[key] += value
        states = [r[0] for r in results]
        status = "failed" if "failed" in states else "passed" if states and all(x=="passed" for x in states) else "blocked"
        return status,{**combined, **{k:sorted(v) for k,v in refs.items() if v}}
    # These two synthetic suites exercise the explicitly gated staging UI with injected fixtures.
    flags = ["--dart-define=ERP_STAGING_SIGNUP_APPROVED=true", "--dart-define=ERP_ENV=staging"] if module in {"account", "billing-staged"} else []
    try:
        result = subprocess.run(
            ["flutter", "test", "--machine", "--no-pub", *flags,
             *["test/" + f for f in files]],
            cwd=root, capture_output=True, text=True, errors="replace",
            timeout=300, check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return "blocked", {}
    return classify(result.stdout, result.returncode, files)


def run(root, commit, report):
    if not SHA.fullmatch(commit):
        raise ValueError("Invalid revision")
    groups = inventory(root)
    modules = []
    for name in MODULES:
        state, counts = run_group(root, groups[name], name)
        modules.append({"module": name, "status": state, "files": len(groups[name]),
                        **{key: counts.get(key, 0) for key in ("passed", "failed", "skipped")},
                        "failed_files": counts.get("failed_files", [])})
        report.write_text(json.dumps({"schema": 1, "commit": commit,
            "scope": "synthetic_flutter", "complete": len(modules) == len(MODULES),
            "modules": modules}, indent=2) + "\n")
        print(f"{name}: {state}; {len(groups[name])} files", flush=True)
        for key in ("failed_files", "skipped_files", "missing_files", "locations"):
            if counts.get(key):
                print(f"{name} {key}: {', '.join(counts[key])}", flush=True)
    return 0 if all(m["status"] == "passed" for m in modules) else 1


def issue_text(report, commit, run_id, attempt):
    """Validate a report and permit only fixed module names/statuses to leave CI."""
    if not SHA.fullmatch(commit) or not re.fullmatch(r"[1-9][0-9]*", run_id) or not re.fullmatch(r"[1-9][0-9]*", attempt):
        raise ValueError("Invalid run identity")
    if (report.get("schema") != 1 or report.get("scope") != "synthetic_flutter"
            or report.get("commit") != commit):
        raise ValueError("Invalid report identity")
    rows = report.get("modules")
    if not isinstance(rows, list) or len(rows) > len(MODULES):
        raise ValueError("Invalid module summary")
    known = {}
    failure_files = {}
    manifest = json.loads((Path(__file__).parent / "m58_quality_manifest.json").read_text())["groups"]
    for row in rows:
        name, status = row.get("module"), row.get("status")
        if name not in MODULES or name in known or status not in {"passed", *FAIL_STATES}:
            raise ValueError("Invalid module result")
        for key in ("files", "passed", "failed", "skipped"):
            if type(row.get(key)) is not int or not 0 <= row[key] <= 100000:
                raise ValueError("Invalid module count")
        if status == "passed" and (row["files"] != len(manifest[name]) or row["passed"] == 0 or row["failed"] or row["skipped"]):
            raise ValueError("Inconsistent pass")
        files = row.get("failed_files", [])
        if not isinstance(files, list) or any(not isinstance(f,str) or f not in manifest[name] for f in files) or len(files) != len(set(files)) or (files and status != "failed"):
            raise ValueError("Invalid failed file evidence")
        known[name] = status
        failure_files[name] = files
    failures = [(name, known.get(name, "blocked")) for name in MODULES
                if known.get(name) != "passed"]
    if not failures and report.get("complete") is True:
        return ""
    return ("Synthetic QA check did not pass. No customer data or raw test logs included.\n\n"
            f"Commit: `{commit}`\n"
            f"Run: https://github.com/AF7xl/almaskan_erp/actions/runs/{run_id} (attempt {attempt})\n\n"
            + "\n".join(f"- {name}: {status}" + (" (" + ", ".join(failure_files.get(name, [])) + ")" if failure_files.get(name) else "") for name, status in failures)
            + "\n\nFailed means a test failed; blocked means evidence is unavailable or incomplete. "
              "Investigate the linked run. No live defect, fix, or deployment is confirmed.\n")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("action", choices=["run", "issue"])
    p.add_argument("--commit", required=True)
    p.add_argument("--report", type=Path, required=True)
    p.add_argument("--run-id")
    p.add_argument("--attempt")
    args = p.parse_args()
    if args.action == "run":
        return run(Path.cwd(), args.commit, args.report)
    report = json.loads(args.report.read_text())
    body = issue_text(report, args.commit, args.run_id, args.attempt)
    if body:
        print(body, end="")
    return 0

if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, TypeError, KeyError, OSError, AttributeError):
        sys.exit("Quality evidence unavailable; inspect this CI run.")
