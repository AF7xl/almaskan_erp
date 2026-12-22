"""Assemble a review-only SQL candidate from the exact audited source scripts.
Run only in a clean disposable CI runner after supabase migration new.
This script never connects to a database or deploys anything.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess

SOURCES=(
    "scripts/m26_registration_candidate.sql",
    "scripts/m34_founder_candidate.sql",
    "scripts/m36_complete_candidate.sql",
    "scripts/m38_founder_totals_candidate.sql",
    "scripts/m44_pilot_candidate.sql",
)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def assemble(root):
    chunks=[]
    hashes={}
    for source in SOURCES:
        raw=(root/source).read_bytes()
        s=raw.decode("utf-8")
        # Exact outer transaction wrappers only; preserve all function bodies.
        match=re.fullmatch(r"(?s)(?:--[^\n]*\n)*begin;\n(.*)\ncommit;\s*",s)
        if not match:
            raise ValueError("Unexpected candidate structure: "+source)
        body=match.group(1)
        if re.search(r"(?im)^\s*(begin|commit);\s*$",body):
            raise ValueError("Unexpected nested SQL transaction: "+source)
        hashes[source]=digest(raw)
        chunks.append("-- Source: "+source+"\n"+body)
    sql="-- REVIEW ONLY: no hosted migration or deployment authorized.\n-- Registration remains disabled by default; no sandbox payment fixture included.\nbegin;\n"+"\n\n".join(chunks)+"\ncommit;\n"
    if "insert into erp_private.registration_gate values(true,false);" not in sql:
        raise ValueError("Registration must default to disabled")
    if "insert into erp_private.launch_pilot_gate values(true,false,date '2027-01-11');" not in sql:
        raise ValueError("Pilot must default to disabled")
    if "stripe_test_bindings" in sql or "apply_stripe_test_invoice" in sql:
        raise ValueError("Sandbox payment fixture is prohibited")
    return sql.encode(),hashes

def main():
    if os.environ.get("GITHUB_ACTIONS")!="true":
        raise SystemExit("Run only in disposable GitHub Actions CI")
    root=Path.cwd()
    revision=subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()
    if revision!=os.environ.get("GITHUB_SHA") or not re.fullmatch(r"[0-9a-f]{40}",revision):
        raise SystemExit("Unexpected checkout revision")
    candidates=list((root/"supabase/migrations").glob("*_m39_commercial_schema_review.sql"))
    if len(candidates)!=1 or not re.fullmatch(r"\d{14}_m39_commercial_schema_review.sql",candidates[0].name):
        raise SystemExit("Create the review migration with the Supabase CLI first")
    if candidates[0].read_text().strip():
        raise SystemExit("Generated migration is not empty")
    sql,hashes=assemble(root)
    out=root/"review-only"
    out.mkdir(exist_ok=False)
    # Keep review artifact outside the migration directory; empty CLI placeholder
    # is removed so no unapproved migration is picked up by later steps.
    filename=candidates[0].name
    candidates[0].unlink()
    (out/"commercial-schema.sql").write_bytes(sql)
    (out/"manifest.json").write_text(json.dumps({"revision":revision,"proposed_filename":filename,
       "sources":hashes,"sha256":digest(sql),"deployment_authorized":False,
       "registration_enabled":False,"pilot_enabled":False,"stripe_test_fixture_included":False},indent=2)+"\n")
    print("REVIEW_PACKAGE_GENERATED: approval and staging verification required")

if __name__=="__main__":
    main()
