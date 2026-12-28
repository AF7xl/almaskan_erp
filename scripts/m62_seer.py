"""Owner-authorized adapter to existing Sentry Seer; no customer data in logs."""
import argparse
import getpass
import json
import re
import urllib.request
from m24_configure_seer import NoRedirect, PROJECT_ID

BASE = "https://de.sentry.io/api/0"
ORG = "infitbooks"

def api(token, method, path, payload=None):
    body = None if payload is None else json.dumps(payload).encode()
    req = urllib.request.Request(BASE+path, data=body, method=method,
        headers={"Authorization":"Bearer "+token, "Content-Type":"application/json"})
    with urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect()).open(req, timeout=20) as response:
        raw = response.read(2_000_001)
        if len(raw)>2_000_000: raise ValueError("Oversized response")
        return json.loads(raw)

def request_fix(call, issue_id, start=False):
    if not re.fullmatch(r"[1-9][0-9]{0,19}", issue_id):
        raise ValueError("Invalid issue ID")
    issue = call("GET", "/issues/"+issue_id+"/")
    if (str(issue.get("id")) != issue_id or str(issue.get("project",{}).get("id")) != PROJECT_ID
        or issue.get("project",{}).get("slug") != "infitbooks" or issue.get("status") != "unresolved"):
        raise ValueError("Wrong project or issue not unresolved")
    path = f"/organizations/{ORG}/issues/{issue_id}/autofix/"
    if not start:
        # Intentionally do not serialize provider state; may contain customer context.
        call("GET", path)
        return "state_read"
    result = call("POST", path, {"stopping_point":"code_changes"})
    if (not isinstance(result,dict) or not re.fullmatch(
        r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", str(result.get("sentry_run_id","")))):
        raise ValueError("Seer start not confirmed; do not retry automatically")
    return "proposal_requested"

def main():
    p = argparse.ArgumentParser()
    p.add_argument("issue_id")
    p.add_argument("--start", action="store_true")
    a = p.parse_args()
    if a.start and input("May consume existing Seer usage and process issue context. Type REQUEST PROPOSAL: ") != "REQUEST PROPOSAL":
        raise SystemExit("Not authorized")
    token = getpass.getpass("Temporary scoped Sentry token: ").strip()
    if not token or any(c.isspace() for c in token): raise SystemExit("Invalid token")
    try:
        print(request_fix(lambda m,p,b=None: api(token,m,p,b),a.issue_id,a.start))
    except (ValueError, OSError, TypeError, AttributeError):
        raise SystemExit("Seer request blocked or not confirmed. No automatic retry.")

if __name__ == "__main__":
    main()
