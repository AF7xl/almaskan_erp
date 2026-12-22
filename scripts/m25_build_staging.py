"""Build and verify a staging-only web bundle. Never deploy or change a backend."""
import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

# Imports must not dirty a fresh approved checkout before its Git gate.
sys.dont_write_bytecode = True

from m25_prepare_web_release import prepare
from m25_verify_web_release import verify

EXISTING_STAGING = "njzotqunubczpvhzmysb"
RESERVED_REFS = {EXISTING_STAGING, "idznjpgcwxkzabgxqfhy"}
REF = r"[a-z0-9]{20}"
KEY = r"sb_publishable_[A-Za-z0-9_-]{20,}"
DSN = r"https://[a-fA-F0-9]{32}@o[0-9]+\.ingest(?:\.[a-z]{2})?\.sentry\.io/[0-9]+"
COMMIT = r"[0-9a-f]{40}"
WEB_IRRELEVANT_GENERATED = {
    b" M windows/flutter/generated_plugin_registrant.cc",
    b" M windows/flutter/generated_plugin_registrant.h",
    b" M windows/flutter/generated_plugins.cmake",
}


def staging_defines(env, commit, *, operator=False):
    if type(operator) is not bool:
        raise ValueError("Explicit staging audience required")
    if not re.fullmatch(COMMIT, commit):
        raise ValueError("A full Git revision is required")
    staging = env.get("INFIT_STAGING_REF", "")
    production = env.get("INFIT_PRODUCTION_REF", "")
    key = env.get("INFIT_STAGING_PUBLIC_KEY", "")
    dsn = env.get("INFIT_STAGING_SENTRY_DSN", "")
    approval = env.get("INFIT_EXISTING_STAGING_APPROVED", "")
    reused = approval == "true" and staging == EXISTING_STAGING
    if (approval not in {"", "true"} or (approval == "true" and not reused)
            or not re.fullmatch(REF, staging)
            or (not re.fullmatch(REF, production) and not (reused and not production))
            or staging == production or production in RESERVED_REFS
            or (staging in RESERVED_REFS and not reused)):
        raise ValueError("Staging and planned production must be distinct commercial project references")
    signup = env.get("INFIT_STAGING_SIGNUP_APPROVED", "")
    if signup not in {"", "true"} or (signup == "true" and not reused):
        raise ValueError("Private signup requires the explicitly approved existing staging project")
    if not re.fullmatch(KEY, key):
        raise ValueError("A staging publishable key is required; secret and service-role keys are refused")
    if dsn and not re.fullmatch(DSN, dsn):
        raise ValueError("Invalid optional public Sentry DSN")
    definitions = {
        "ERP_ENV": "staging",
        "ERP_BACKEND_URL": f"https://{staging}.supabase.co",
        "ERP_BACKEND_PUBLIC_KEY": key,
        "ERP_PROJECT_REF": staging,
        "ERP_OTHER_HOSTED_REF": production,
        "ERP_COMMERCIAL_REGISTRATION": "false" if reused and signup != "true" else "true",
        "ERP_STAGING_SIGNUP_APPROVED": "true" if signup == "true" else "false",
        "ERP_EXISTING_STAGING_APPROVED": "true" if reused else "false",
        "ERP_OPERATOR_CONSOLE": "true" if operator else "false",
        "ERP_FOUNDER_PREVIEW": "true" if operator else "false",
        "ERP_LOCAL_DIAGNOSTICS": "false",
        "ERP_SENTRY_TEST": "false",
        "ERP_RECOVERY_LAB": "false",
        "ERP_REPAIR_LAB": "false",
        "ERP_RELEASE": f"infitbooks@{commit}",
    }
    if dsn:
        definitions["SENTRY_DSN"] = dsn
    return [f"--dart-define={name}={value}" for name, value in definitions.items()]


def git(root, *args):
    return subprocess.check_output(["git", *args], cwd=root, text=True).strip()


def assert_clean(root, commit, *, after_flutter=False):
    # Initial checkout must be clean. Flutter pub get regenerates these
    # tracked Windows-only files even on Linux. They are not web inputs.
    # Permit only exact unstaged modifications once our build has started;
    # still reject staged changes, additions, deletions, renames and all
    # other paths, including pubspec.lock and Dart source.
    status = subprocess.check_output(
        ["git", "status", "--porcelain=v1", "-z", "--untracked-files=all"], cwd=root
    )
    records = set(status.split(b"\0")) - {b""}
    allowed = WEB_IRRELEVANT_GENERATED if after_flutter else set()
    if git(root, "rev-parse", "HEAD") != commit or records - allowed:
        raise ValueError("Use a clean checkout of the approved revision")


def build(root, env, *, operator=False):
    root = Path(root).resolve()
    commit = git(root, "rev-parse", "HEAD")
    if env.get("INFIT_APPROVED_COMMIT") != commit:
        raise ValueError("Set INFIT_APPROVED_COMMIT to the reviewed full commit")
    assert_clean(root, commit)
    defines = staging_defines(env, commit, operator=operator)
    flutter = shutil.which("flutter")
    if not flutter:
        raise ValueError("Flutter not available in PATH")
    output = root / "build" / "web"
    if output.exists() or output.is_symlink() or output.parent.is_symlink():
        raise ValueError("Use a fresh checkout without an existing build/web directory")
    subprocess.run([flutter, "pub", "get", "--enforce-lockfile"], cwd=root, check=True)
    assert_clean(root, commit, after_flutter=True)
    subprocess.run([flutter, "build", "web", "--release", "--target", "lib/main.dart", *defines],
                   cwd=root, check=True)
    assert_clean(root, commit, after_flutter=True)
    target = "staging-operator" if operator else "staging"
    prepare(output, target, commit)
    verify(output, target, commit)
    return output, commit


if __name__ == "__main__":
    try:
        parser = argparse.ArgumentParser(description=__doc__)
        parser.add_argument("--operator", action="store_true", help="Separate private staging operator console")
        args = parser.parse_args()
        path, revision = build(Path(__file__).resolve().parent.parent, os.environ, operator=args.operator)
        print("INFIT_STAGING_BUNDLE_READY", "operator" if args.operator else "customer", path, revision)
        print("Not deployed. Verify hosted access controls and backend configuration before use.")
    except (ValueError, OSError, subprocess.CalledProcessError):
        raise SystemExit("Staging package not ready. Check approved revision, clean checkout, "
                         "separate project refs, public key, Flutter and build output.")
