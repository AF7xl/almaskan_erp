"""Create an approved production package only; no deployment or backend mutation."""
import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
sys.dont_write_bytecode=True
from m25_build_staging import git,assert_clean,REF,KEY,DSN,COMMIT,RESERVED_REFS
from m25_prepare_web_release import prepare
from m25_verify_web_release import verify

def production_defines(env,commit,*,operator=False):
    p=env.get("INFIT_PRODUCTION_REF","")
    staging=env.get("INFIT_STAGING_REF","")
    key=env.get("INFIT_PRODUCTION_PUBLIC_KEY","")
    dsn=env.get("INFIT_PRODUCTION_SENTRY_DSN","")
    if (type(operator) is not bool or env.get("INFIT_PRODUCTION_BUILD_APPROVED")!="true"
        or not re.fullmatch(COMMIT,commit) or not re.fullmatch(REF,p)
        or not re.fullmatch(REF,staging) or p==staging or p in RESERVED_REFS
        or not re.fullmatch(KEY,key) or not re.fullmatch(DSN,dsn)
        or dsn==env.get("INFIT_STAGING_SENTRY_DSN","")):
        raise ValueError("Explicit approval, separate production project and monitoring required")
    definitions={
      "ERP_ENV":"production","ERP_BACKEND_URL":f"https://{p}.supabase.co",
      "ERP_BACKEND_PUBLIC_KEY":key,"ERP_PROJECT_REF":p,"ERP_OTHER_HOSTED_REF":staging,
      "ERP_COMMERCIAL_REGISTRATION":"true","ERP_EXISTING_STAGING_APPROVED":"false",
      "ERP_OPERATOR_CONSOLE":str(operator).lower(),"ERP_FOUNDER_PREVIEW":str(operator).lower(),
      "ERP_LOCAL_DIAGNOSTICS":"false","ERP_SENTRY_TEST":"false","ERP_RECOVERY_LAB":"false",
      "ERP_REPAIR_LAB":"false","ERP_DOCUMENT_DESIGNS":"true",
      "ERP_RELEASE":f"infitbooks@{commit}","SENTRY_DSN":dsn,
    }
    return [f"--dart-define={k}={v}" for k,v in definitions.items()]

def build(root, env, *, operator=False):
    root = Path(root).resolve()
    commit = git(root, "rev-parse", "HEAD")
    if env.get("INFIT_APPROVED_COMMIT") != commit:
        raise ValueError("Set INFIT_APPROVED_COMMIT to the reviewed full commit")
    assert_clean(root, commit)
    defines = production_defines(env, commit, operator=operator)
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
    target = "operator" if operator else "production"
    prepare(output, target, commit)
    verify(output, target, commit)
    return output, commit

if __name__=="__main__":
    try:
        parser=argparse.ArgumentParser(description=__doc__)
        parser.add_argument("--operator",action="store_true")
        args=parser.parse_args()
        output,commit=build(Path(__file__).resolve().parent.parent,os.environ,operator=args.operator)
        print("PRODUCTION_PACKAGE_READY_NOT_DEPLOYED",output,commit)
    except (ValueError,OSError,subprocess.CalledProcessError):
        raise SystemExit("Production package blocked. Check approval, clean revision, separate refs and monitoring.")
