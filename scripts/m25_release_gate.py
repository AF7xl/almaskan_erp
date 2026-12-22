"""Fail-closed, read-only verification of an exact main revision and approval environment."""
import json
import os
import re
import urllib.parse
import urllib.request

REPO = "AF7xl/almaskan_erp"
OWNER = "AF7xl"
OWNER_ID = 153753115
ENV = "infitbooks-production"
BASE = f"https://api.github.com/repos/{REPO}"
WORKFLOWS = ("erp-validation.yml", "erp-database-validation.yml",
             "m35-pricing-readiness.yml", "m32-customer-acceptance.yml")
SHA = re.compile(r"[0-9a-f]{40}")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def github_get(token, path):
    req = urllib.request.Request(BASE + path, headers={
        "Authorization": "Bearer " + token,
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    })
    with urllib.request.build_opener(NoRedirect()).open(req, timeout=20) as response:
        return json.load(response)


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def check_environment(env, policies):
    require(env.get("name") == ENV, "Wrong approval environment")
    reviewers = [r for r in env.get("protection_rules", []) if r.get("type") == "required_reviewers"]
    require(len(reviewers) == 1, "Missing mandatory reviewer rule")
    users = reviewers[0].get("reviewers", [])
    require(len(users) == 1 and users[0].get("type") == "User"
            and users[0].get("reviewer", {}).get("id") == OWNER_ID
            and users[0].get("reviewer", {}).get("login", "").lower() == OWNER.lower(),
            "Founder must be the sole required reviewer")
    require(env.get("deployment_branch_policy") ==
            {"protected_branches": False, "custom_branch_policies": True},
            "Environment must restrict deployment branches")
    rows = policies.get("branch_policies", [])
    require(policies.get("total_count") == 1 and len(rows) == 1
            and rows[0].get("name") == "main" and rows[0].get("type") == "branch",
            "Environment must permit only the main branch (not tags or patterns)")


def check_ci(data, revision):
    runs = data.get("workflow_runs", [])
    require(bool(runs), "No validation for this revision")
    # API returns most recent runs first. Fail if latest is running or failed.
    latest = runs[0]
    require(latest.get("head_sha") == revision and latest.get("head_branch") == "main"
            and latest.get("event") in {"push", "workflow_dispatch"}
            and latest.get("status") == "completed" and latest.get("conclusion") == "success",
            "Latest exact main revision validation has not passed")


def verify(get, revision, ref, event, repository):
    require(repository.lower() == REPO.lower(), "Wrong repository")
    require(event == "workflow_dispatch" and ref == "refs/heads/main", "Manual main run required")
    require(bool(SHA.fullmatch(revision)), "Full revision required")
    require(get("/git/ref/heads/main").get("object", {}).get("sha") == revision,
            "Main advanced or approved revision is incorrect")
    check_environment(get(f"/environments/{ENV}"),
                      get(f"/environments/{ENV}/deployment-branch-policies?per_page=100"))
    for workflow in WORKFLOWS:
        query = urllib.parse.urlencode({"branch": "main", "head_sha": revision, "per_page": 10})
        check_ci(get(f"/actions/workflows/{workflow}/runs?{query}"), revision)


def main():
    token = os.environ.get("GITHUB_TOKEN", "")
    try:
        require(bool(token), "Read-only GitHub token required")
        revision = os.environ.get("APPROVED_REVISION", "")
        require(revision == os.environ.get("GITHUB_SHA"), "Selected commit does not match run")
        verify(lambda path: github_get(token, path), revision,
               os.environ.get("GITHUB_REF", ""), os.environ.get("GITHUB_EVENT_NAME", ""),
               os.environ.get("GITHUB_REPOSITORY", ""))
    except (ValueError, TypeError, KeyError, OSError):
        raise SystemExit("RELEASE_GATE_BLOCKED: exact revision, green CI or owner approval environment not verified.")
    print("RELEASE_GATE_PREFLIGHT_PASS: no hosting or database changes performed.")


if __name__ == "__main__":
    main()
