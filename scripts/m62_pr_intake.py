"""Trusted-base read-only assessment of AI or human proposed changes."""
import json
import os
import re
import subprocess
from m62_novel_repair import route_pr, assess, THEME

def gh(path):
    raw=subprocess.check_output(["gh","api",path],timeout=30)
    if len(raw)>2_000_000: raise ValueError("Oversized response")
    return json.loads(raw)

def main():
    number=os.environ.get("PR_NUMBER","")
    if not re.fullmatch(r"[1-9][0-9]{0,9}",number): raise ValueError("Invalid PR")
    repo="repos/AF7xl/almaskan_erp"
    pr=gh(f"{repo}/pulls/{number}")
    current=gh(f"{repo}/git/ref/heads/main")["object"]["sha"]
    files=gh(f"{repo}/pulls/{number}/files?per_page=100")
    decision=route_pr(pr,files,current)
    if decision=="inspect_exact_candidate":
        import base64
        def read(sha):
            data=gh(f"{repo}/contents/{THEME}?ref={sha}")
            if data.get("type")!="file" or data.get("encoding")!="base64": raise ValueError("Invalid file")
            return base64.b64decode(data["content"]).decode("utf-8")
        decision=assess(read(current),read(pr["head"]["sha"]),[THEME])
        if gh(f"{repo}/pulls/{number}")["head"]["sha"]!=pr["head"]["sha"] or gh(f"{repo}/git/ref/heads/main")["object"]["sha"]!=current:
            decision="blocked"
    print(json.dumps({"pr":int(number),"decision":decision,"authorization":False}))
if __name__=="__main__":
    try: main()
    except (ValueError, OSError, TypeError, KeyError, AttributeError, subprocess.SubprocessError):
        raise SystemExit("Proposal intake blocked")
