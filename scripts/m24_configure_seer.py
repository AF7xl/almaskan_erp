"""Owner-run setup; no stored token, no issue data, no PR/merge/deployment."""
import argparse
import getpass
import json
import urllib.error
import urllib.request

PROJECT_URL = "https://de.sentry.io/api/0/projects/infitbooks/infitbooks/"
PROJECT_ID = "4512626756288592"
DESIRED = {"seerScannerAutomation": True, "autofixAutomationTuning": "low"}
LEVELS = {"off", "super_low", "low", "medium", "high", "always"}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def request(token, method, payload=None):
    # This project uses the German data region. Contact the official regional
    # API directly, rather than relying on forwarding credentials on redirects.
    body = None if payload is None else json.dumps(payload).encode()
    req = urllib.request.Request(PROJECT_URL, data=body, method=method, headers={
        "Authorization": "Bearer " + token, "Accept": "application/json",
        "Content-Type": "application/json",
    })
    with urllib.request.build_opener(NoRedirect()).open(req, timeout=20) as response:
        return json.load(response)


def settings(data):
    if (not isinstance(data, dict) or str(data.get("id")) != PROJECT_ID
            or data.get("slug") != "infitbooks"):
        raise ValueError("Project identity could not be verified")
    scanner = data.get("seerScannerAutomation")
    tuning = data.get("autofixAutomationTuning")
    if type(scanner) is not bool or tuning not in LEVELS:
        raise ValueError("Project automation settings unavailable; no verified configuration")
    return {"seerScannerAutomation": scanner, "autofixAutomationTuning": tuning}


def configure(call, apply=False):
    before = settings(call("GET"))
    if not apply or before == DESIRED:
        return before, before
    # Do not silently lower an already more aggressive manually chosen setting.
    if before["autofixAutomationTuning"] in {"medium", "high", "always"}:
        raise ValueError("Existing tuning is stronger; review manually")
    call("PUT", DESIRED.copy())
    after = settings(call("GET"))
    if after != DESIRED:
        raise ValueError("Sentry did not confirm requested settings")
    return before, after


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true", help="Enable conservative new-issue automation")
    args = parser.parse_args()
    if args.apply:
        print("This may consume Seer usage. Check your existing plan and limits first.")
        if input("Type ENABLE INFITBOOKS to proceed: ") != "ENABLE INFITBOOKS":
            raise SystemExit("No changes made.")
    token = getpass.getpass("Temporary Sentry project:read token (not DSN): ").strip()
    if not token or any(c.isspace() for c in token):
        raise SystemExit("No valid token supplied.")
    try:
        before, after = configure(lambda method, data=None: request(token, method, data), args.apply)
    except urllib.error.HTTPError as error:
        raise SystemExit(f"Sentry configuration not verified (HTTP {error.code}). No retry attempted.")
    except (ValueError, OSError, TypeError):
        raise SystemExit("Sentry configuration not verified. Check token, project permissions or feature availability.")
    print("Before:", json.dumps(before))
    print("Current:", json.dumps(after))
    if after == DESIRED:
        print("INFIT_SEER_SETTINGS_VERIFIED")
    else:
        print("Read-only check. Re-run with --apply if authorized.")
    print("No PR, merge, deployment or billing change requested. New-issue execution still needs observation.")


if __name__ == "__main__":
    main()
