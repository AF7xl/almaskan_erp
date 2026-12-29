"""Run only independently constrained one-literal candidate in trusted checkout."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from m62_novel_repair import assess, violations, THEME
from m62_failure_evidence import confirmed

def retest(folder):
    p=Path(THEME)
    before=p.read_bytes()
    after=(folder/"candidate.dart").read_bytes()
    decision=json.loads((folder/"decision.json").read_text())
    def require(ok):
        if not ok: raise ValueError("Exact proposal proof missing")
    require(decision["decision"]=="candidate_retest_required" and decision["authorization"] is False)
    require(hashlib.sha256(after).hexdigest()==decision["candidate_sha256"])
    require(assess(before.decode(),after.decode(),[THEME])=="candidate_retest_required")
    require(violations(before.decode())==[decision["diagnosis"]])
    require(subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()==decision["base"])
    args=["flutter","test","--no-pub","--machine","test/m62_theme_invariants_test.dart"]
    failure=subprocess.run(args,capture_output=True,text=True,timeout=180)
    require(failure.returncode!=0 and confirmed(failure.stdout+"\n"+failure.stderr,decision["diagnosis"]))
    try:
        p.write_bytes(after)
        for extra in ([],["--platform","chrome"]):
            subprocess.run(["flutter","test","--no-pub",*extra,"test/m62_theme_invariants_test.dart",
                "test/einvoice_practice_workspace_test.dart"],check=True,timeout=240)
        result={**decision,"status":"verified_candidate","native":True,"chrome":True,"merged":False}
        (folder/"retest.json").write_text(json.dumps(result))
        print("M62_TRUSTED_PROPOSAL_RETEST_PASS")
    finally:
        p.write_bytes(before)

if __name__=="__main__":
    try: retest(Path(sys.argv[1]))
    except (ValueError,OSError,TypeError,KeyError,subprocess.SubprocessError):
        raise SystemExit("Proposal retest failed; no merge or deployment")
