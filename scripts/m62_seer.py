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

def issue_path(call, issue_id):
    if not re.fullmatch(r"[1-9][0-9]{0,19}", issue_id):
        raise ValueError("Invalid issue ID")
    issue = call("GET", "/issues/"+issue_id+"/")
    if (str(issue.get("id")) != issue_id or str(issue.get("project",{}).get("id")) != PROJECT_ID
        or issue.get("project",{}).get("slug") != "infitbooks" or issue.get("status") != "unresolved"):
        raise ValueError("Wrong project or issue not unresolved")
    return f"/organizations/{ORG}/issues/{issue_id}/autofix/"

def request_fix(call, issue_id, start=False, *, include_run_id=False):
    path = issue_path(call, issue_id)
    if not start:
        # Intentionally do not serialize provider state; may contain customer context.
        call("GET", path)
        return "state_read"
    result = call("POST", path, {"stopping_point":"code_changes"})
    if (not isinstance(result,dict) or not re.fullmatch(
        r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", str(result.get("sentry_run_id","")))):
        raise ValueError("Seer start not confirmed; do not retry automatically")
    if include_run_id:
        run = result.get("run_id")
        if type(run) is not int or run <= 0:
            raise ValueError("Run ID not confirmed; inspect dashboard, do not retry")
        return f"proposal_requested run_id={run}"
    return "proposal_requested"

def verify_proposal(call, issue_id, run_id):
    """Confirm an exact completed run with changes to the intended repo only.

    A generated change is evidence of generation, not a safe or tested fix.
    Never serialize prompts, source diffs, or provider issue context.
    """
    if type(run_id) is not int or run_id <= 0:
        raise ValueError("Invalid run ID")
    response = call("GET", issue_path(call, issue_id))
    state = response.get("autofix") if isinstance(response, dict) else None
    if not isinstance(state, dict) or type(state.get("run_id")) is not int or state["run_id"] != run_id:
        raise ValueError("Requested Seer run not confirmed")
    if state.get("status") != "COMPLETED":
        return "proposal_not_confirmed"
    request = state.get("request") or {}
    if str(request.get("project_id")) != PROJECT_ID:
        raise ValueError("Unexpected Seer project")
    repos = request.get("repos")
    if not isinstance(repos, list) or len(repos) != 1 or not isinstance(repos[0], dict):
        raise ValueError("Unexpected Seer repository scope")
    repo = repos[0]
    if str(repo.get("owner", "")).lower() != "af7xl" or repo.get("name") != "almaskan_erp":
        raise ValueError("Unexpected Seer repository")
    external_id = repo.get("external_id")
    codebases = state.get("codebases")
    if not isinstance(external_id, str) or not isinstance(codebases, dict) or set(codebases) != {external_id}:
        raise ValueError("Unexpected generated codebase scope")
    codebase = codebases[external_id]
    changes = codebase.get("file_changes") if isinstance(codebase, dict) else None
    if not isinstance(changes, list) or not changes or not all(isinstance(c,dict) and c for c in changes):
        return "proposal_not_confirmed"
    return "proposal_generated_requires_independent_retest"

def main():
    p = argparse.ArgumentParser()
    p.add_argument("issue_id")
    mode = p.add_mutually_exclusive_group()
    mode.add_argument("--start", action="store_true")
    mode.add_argument("--verify-run-id", type=int)
    a = p.parse_args()
    if a.start and input("May consume existing Seer usage and process issue context. Type REQUEST PROPOSAL: ") != "REQUEST PROPOSAL":
        raise SystemExit("Not authorized")
    token = getpass.getpass("Temporary scoped Sentry token: ").strip()
    if not token or any(c.isspace() for c in token): raise SystemExit("Invalid token")
    try:
        call = lambda m,p,b=None: api(token,m,p,b)
        if a.verify_run_id is not None:
            print(verify_proposal(call,a.issue_id,a.verify_run_id))
        else:
            print(request_fix(call,a.issue_id,a.start,include_run_id=a.start))
    except (ValueError, OSError, TypeError, AttributeError):
        raise SystemExit("Seer request blocked or not confirmed. No automatic retry.")

if __name__ == "__main__":
    main()
