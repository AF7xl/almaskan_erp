"""Trusted-base read-only assessment of AI or human proposed changes."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
from m62_novel_repair import route_pr, assess, THEME, violations

def gh(path):
    raw=subprocess.check_output(["gh","api",path],timeout=30)
    if len(raw)>2_000_000: raise ValueError("Oversized response")
    return json.loads(raw)

def intake(number):
    if not re.fullmatch(r"[1-9][0-9]{0,9}",number): raise ValueError("Invalid PR")
    repo="repos/AF7xl/almaskan_erp"
    pr=gh(f"{repo}/pulls/{number}")
    current=gh(f"{repo}/git/ref/heads/main")["object"]["sha"]
    files=gh(f"{repo}/pulls/{number}/files?per_page=100")
    decision=route_pr(pr,files,current)
    candidate=None
    diagnosis=None
    if decision=="inspect_exact_candidate":
        import base64
        def read(sha):
            data=gh(f"{repo}/contents/{THEME}?ref={sha}")
            if data.get("type")!="file" or data.get("encoding")!="base64": raise ValueError("Invalid file")
            return base64.b64decode(data["content"]).decode("utf-8")
        before=read(current)
        after=read(pr["head"]["sha"])
        decision=assess(before,after,[THEME])
        if gh(f"{repo}/pulls/{number}")["head"]["sha"]!=pr["head"]["sha"] or gh(f"{repo}/git/ref/heads/main")["object"]["sha"]!=current:
            decision="blocked"
        if decision=="candidate_retest_required":
            # Workspace must actually be the trusted base. No PR checkout.
            if subprocess.check_output(["git","rev-parse","HEAD"],text=True).strip()!=current or Path(THEME).read_text()!=before:
                decision="blocked"
            else:
                candidate=after
                diagnosis=violations(before)[0]
    result={"pr":int(number),"decision":decision,"authorization":False}
    if candidate is not None:
        result.update({"base":current,"head":pr["head"]["sha"],"diagnosis":diagnosis,
                       "candidate_sha256":hashlib.sha256(candidate.encode()).hexdigest()})
    return result,candidate

def main():
    result,candidate=intake(os.environ.get("PR_NUMBER",""))
    if candidate is not None:
        target=Path(os.environ["RUNNER_TEMP"])/"m62-proposal"
        target.mkdir(mode=0o700)
        (target/"candidate.dart").write_text(candidate)
        (target/"decision.json").write_text(json.dumps(result))
    print(json.dumps(result))
if __name__=="__main__":
    try: main()
    except (ValueError, OSError, TypeError, KeyError, AttributeError, subprocess.SubprocessError):
        raise SystemExit("Proposal intake blocked")
