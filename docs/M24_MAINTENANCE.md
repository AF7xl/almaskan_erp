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
Synthetic issue creation, retrieval and closure passed both direct GitHub smoke issue #2 and GitHub Actions workflow 49746787855 (M24_SYNTHETIC_WORKFLOW_ISSUE_DELIVERY_PASS). Owner-assignment smoke run 49748686797 also passed. Future sanitized CI reports are assigned to the repository owner AF7xl, enabling native GitHub notifications subject to the owner's email/mobile preferences. The automatic workflow-run trigger has not yet been observed on a real regression; notification receipt is not independently verified.

## Controlled AI-assisted repair

A regression issue is a signal, not a diagnosis. Inspect relevant failure
logs only in an authorized context, redact sensitive values, reproduce using
fictional fixtures, identify root cause, add a regression test and propose
the smallest reviewable patch. Keep billing, tenant boundaries, auth, backup
and e-invoice release gates locked. Do not automatically merge, deploy,
alter hosted data, pay for services, or post raw logs. An authorized person
reviews risky changes. Track issue, commit, tests and rollback decision.

## Maintenance centre

The separate operator console now has a maintenance page showing fixed-format open CI reports from the latest 100 open public GitHub issues. Uses a bounded, timed, unauthenticated public read request; no ERP credentials or customer data are sent. Only issue number and validated title are displayed, no arbitrary issue body. Unavailable feed is not a healthy state. The normal ERP and demo do not navigate to this page. CI acceptance pending. This is not a live customer incident count or uptime measure.

## Remaining

- Synthetic issue delivery and cleanup passed without breaking main. Real workflow-run trigger and human notification acknowledgment remain acceptance checks.
- Existing hourly ChatGPT ERP Security Watch was updated successfully to inspect failed main-branch runs and new CI reports, propose causes/fixes/tests and notify only on meaningful changes. Read-only, no deployment, code changes or duplicate watch. First run of extended prompt still needs acceptance.
- Optional local runtime counters and generic framework/startup error screens are implemented behind ERP_LOCAL_DIAGNOSTICS (off by default), with a bounded 32-event in-memory buffer and fixed categories; no identifiers, exception strings, stacks, or network calls. Initial application CI passed 49746868303. Remote collection, availability probes, retention, alert acknowledgment, and production rollback remain deployment gates. No third-party crash service enabled.
- Production recovery/rollback drills, backup restore, founder enrollment,
  real Stripe webhook acceptance and live e-invoice/security gates remain.
  No new services purchased. No autonomous production patching.


## Founder-approved maintenance policy

Routine, low-risk issues (cosmetic presentation, non-business UI behavior,
or isolated non-financial technical defects) may be investigated, patched on a
dedicated branch, and tested without asking the founder for each action.
The repair must reproduce the issue, add or preserve regression checks, run
the full relevant CI suite, and be reviewable. Staging updates may be automated
once isolated staging and its rollback are verified.

A small diff is not automatically low risk. Changes to calculations, VAT,
e-invoicing, accounting records, payments, subscriptions, authorization, tenant
isolation, migrations, storage access, security, credentials, dependencies,
deployment infrastructure, or any ambiguous scope require qualified technical
review and the founder's explicit approval before production. An uncertain
incident is escalated, not silently retried or classified as routine.

The initial production release and major production updates require explicit
founder approval. Until the controlled deployment/rollback workflow is
accepted, all production updates remain approval-gated. A future narrowly
defined low-risk release lane may be enabled only after explicit policy and
rollback acceptance. It must never bypass CI or review requirements. Keep an
incident and release audit history. Do not enable auto-merge or write to the
live database from Sentry. Existing AI-assisted fixes and hosted deployment
are not yet verified; this document defines the required operating policy,
not a deployed automatic repair service.


## Repair handoff acceptance

GitHub application validation now runs on pull requests into main and the
e-invoicing development branch. The database validation also runs on PRs
modifying backend, scripts or workflows. Risk routing runs on the checked-out
merge candidate, compares against the exact base commit and blocks the
isolated Seer lab files. Only a narrow presentation-only diff can qualify as
a routine candidate. All other or uncertain diff scopes require review.
This output is advisory, not a trusted approval signal or an auto-merge rule:
a PR can modify CI code, a file allowlist cannot establish semantic safety,
and branch protection/deployment controls must be configured independently.
No production secrets are used and no deployment is performed.

In Sentry, restrict GitHub access to the InfitBooks repository. Enable native
Seer new-issue scanning and a conservative Autofix automation level if the
account plan permits it; confirm cost limits before enabling paid features.
Do not enable automatic production merging. See
https://docs.sentry.io/api/projects/update-a-project/ and
https://docs.sentry.io/api/seer/start-seer-issue-fix/.
Select the known repairExercise issue, generate the proposed code change and
verify the PR targets only lab/seer-repair-exercise; both unchanged lab tests
must pass. If Seer cannot select the lab branch, inspect the proposed diff
instead and do not create a PR against main. The root cause analysis has been
observed, but code generation, automatic scanning and a Seer-authored PR are
not yet verified. A private repository is recommended before real incident
automation; do not publish customer data or raw incident contents.
