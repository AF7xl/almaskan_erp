# M24 — Automated maintenance and regression reporting

## Implemented

The existing push validation runs Flutter analysis/tests, Windows/web builds,
isolated public demo and operator console builds, PDF fixture acceptance,
database migration replay, tenant isolation, authentication, subscriptions
and e-invoice contracts. M23 canonical migration replay passed 49744540742;
separate operator console compilation passed 49744794586.

M24 adds scripts/m24_ci_triage.py, test_m24_ci_triage.py and
.github/workflows/erp-maintenance-triage.yml. The reporter watches completed
main-branch push runs of the two named validation workflows, only for this
repository. It checks the exact run and attempt via GitHub API, classifies
failed jobs/steps by a fixed allowlist and opens a regression issue with
the run ID, attempt, commit and safe failure categories. Unknown names
become generic categories. No raw logs, artifacts, API secrets, financial
records, personal data or customer inputs are included. It does not check
out a pull request or execute a failed workflow's artifacts. The reporting
job has read-only contents/actions and issue-write permission, not a
deployment or repository-write token. Same-attempt concurrency and existing
issue lookup reduce duplicate reports. GitHub search is eventually
consistent, so duplicate issue suppression is best-effort, not a ledger
guarantee. The triage unit tests passed in application run 49745775278.
Synthetic issue creation, retrieval and closure passed both direct GitHub smoke issue #2 and GitHub Actions workflow 49746787855 (M24_SYNTHETIC_WORKFLOW_ISSUE_DELIVERY_PASS). The automatic workflow-run trigger has not yet been observed on a real regression; notification receipt is not independently verified.

## Controlled AI-assisted repair

A regression issue is a signal, not a diagnosis. Inspect relevant failure
logs only in an authorized context, redact sensitive values, reproduce using
fictional fixtures, identify root cause, add a regression test and propose
the smallest reviewable patch. Keep billing, tenant boundaries, auth, backup
and e-invoice release gates locked. Do not automatically merge, deploy,
alter hosted data, pay for services, or post raw logs. An authorized person
reviews risky changes. Track issue, commit, tests and rollback decision.

## Remaining

- Synthetic issue delivery and cleanup passed without breaking main. Real workflow-run trigger and human notification acknowledgment remain acceptance checks.
- Extend existing read-only ERP Security Watch, if accessible, for M23
  operator policy drift, unresolved regression issues and failed build checks.
  Do not create a duplicate hourly task. No scheduler changes made in this
  step because the existing task lookup was unavailable.
- Optional local runtime counters and generic framework/startup error screens are implemented behind ERP_LOCAL_DIAGNOSTICS (off by default), with a bounded 32-event in-memory buffer and fixed categories; no identifiers, exception strings, stacks, or network calls. Final application CI pending. Remote collection, availability probes, retention, alert acknowledgment, and production rollback remain deployment gates. No third-party crash service enabled.
- Production recovery/rollback drills, backup restore, founder enrollment,
  real Stripe webhook acceptance and live e-invoice/security gates remain.
  No new services purchased. No autonomous production patching.
