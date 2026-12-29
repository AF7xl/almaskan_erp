"""Sanitized CI failure summary. Never reads job logs or repository/customer data."""
import json
import re
import sys

WORKFLOWS={"ERP validation":"application","ERP local database validation":"database","M49 browser customer acceptance":"qa_browser","M50 controlled QA repair":"qa_repair"}
JOBS={"validate":"application","windows-release":"windows","integration":"database","chrome-customer-journey":"qa_customer_journey","chrome-component-regression":"qa_components","triage":"qa_triage","publish-candidate":"qa_candidate","report":"qa_report"}
STEPS={
 "Chrome UI through registration, estimation, quote, invoice, payment and reports":"qa_browser_journey",
 "Chrome component interaction regression (provider fixtures, no real sends)":"qa_browser_components",
 "PDF rendering and content regression":"qa_pdf_render",
 "Validate browser test code":"qa_analysis",
 "Founder QA status parser and UI regression":"qa_founder_status",
 "Apply approved narrow recipe":"qa_recipe",
 "Read trusted failed QA run and open sanitized incident":"qa_intake",
 "Publish only the verified QA test repair, never main":"qa_draft_candidate",
 "Analyze":"flutter_analysis","Test":"flutter_tests","Build web":"web_build",
 "Build Windows release":"windows_build",
 "Compile separate operator web console":"operator_build",
 "Compile standalone synthetic demo and check isolation":"demo_isolation",
 "PDF design rendering and content acceptance":"pdf_acceptance",
 "M22 Stripe sandbox SDK and reconciliation tests (no provider credentials)":"stripe_contract",
 "Replay migrations in disposable local Supabase":"migration_replay",
 "Verify signed Stripe fixture activates isolated ERP exactly once":"stripe_erp_integration",
 "Verify signed Stripe and durable receipt activate isolated ERP exactly once":"stripe_erp_integration",
 "M27 ASP billing reconciliation (synthetic only)":"asp_billing_reconciliation",
 "Verify registration, MFA review, trial and same-customer paid rehearsal":"customer_journey",
 "M29 private backend incident reporting tests":"backend_incident_reporting",
 "Verify real MFA super-admin isolation and audited operations":"operator_security",
 "Verify signed-token subscription access, expiry and renewal":"subscription_access",
 "Verify atomic onboarding, replay and tenant isolation":"tenant_isolation",
 "Verify limited employee permissions, scope and revocation":"employee_permissions",
 "Verify operator security health report":"security_health",
 "Verify subscription state, renewal and payment replay boundaries":"billing_ledger",
}
FAILURES={"failure","timed_out","action_required","startup_failure"}
SHA=re.compile(r"^[0-9a-f]{40}$")
def summarize(run,jobs):
    if not isinstance(run,dict) or not isinstance(jobs,list):
        raise ValueError("Invalid workflow metadata")
    workflow=WORKFLOWS.get(run.get("name"))
    sha=run.get("head_sha")
    run_id=run.get("id")
    attempt=run.get("run_attempt")
    if (not workflow or not isinstance(sha,str) or not SHA.fullmatch(sha)
        or type(run_id) is not int or run_id<=0 or type(attempt) is not int or attempt<=0
        or run.get("conclusion") not in FAILURES):
        raise ValueError("Unrecognized failed workflow")
    findings=set()
    for job in jobs:
        if not isinstance(job,dict) or job.get("conclusion") not in FAILURES:
            continue
        category=JOBS.get(job.get("name"),"other_job")
        steps=job.get("steps")
        failed=[STEPS.get(s.get("name"),"other_step") for s in steps
            if isinstance(s,dict) and s.get("conclusion") in FAILURES] if isinstance(steps,list) else []
        for step in failed or ["job_failed"]:
            findings.add((category,step))
    return {"workflow":workflow,"commit":sha,"run_id":run_id,"attempt":attempt,
        "findings":[{"job":j,"check":s} for j,s in sorted(findings or {("unknown","inspect_workflow")})]}

def issue_body(report,repo):
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+",repo):
        raise ValueError("Invalid repository")
    return (
        "Automated regression report. No customer data or raw logs included.\n\n"
        f"Workflow: {report['workflow']}\n\nCommit: `{report['commit']}`\n\n"
        f"Run: https://github.com/{repo}/actions/runs/{report['run_id']}\n\n"
        "Failed checks:\n"+"\n".join("- "+x["job"]+": "+x["check"] for x in report["findings"])+
        "\n\nReproduce with synthetic data and review a tested fix before deployment."
    )

def main():
    raw=sys.stdin.read(524289)
    if len(raw)>524288:
        raise ValueError("Oversized workflow metadata")
    data=json.loads(raw)
    print(json.dumps(summarize(data["run"],data["jobs"]),sort_keys=True))
if __name__=="__main__":
    try:
        main()
    except (ValueError,TypeError,KeyError,RecursionError):
        raise SystemExit("Invalid failure metadata; inspect workflow in GitHub.")
