# M50 — controlled QA repair and founder evidence

This branch is an isolated QA proof, not a production release. It starts from
M49's browser acceptance revision and does not alter accounting, tax, Wafeq,
Stripe, tenant isolation, security, database schema, or production settings.

## Observed acceptance case

- Original failing GitHub run: 51063528900, attempt 1.
- Two browser credit-PDF tests timed out. Candidate: use widget test real async
  asset loading, retain both PDF signatures and immutable-credit assertions.
- Statement test matched a heading and button with identical text. Candidate:
  target the FilledButton specifically. Existing financial assertions remain.
- Recipes require the exact reviewed source blob hashes and actual matching
  failure log signatures. Unrecognized or changed code fails closed.
- A sanitized GitHub bot incident is visible to the founder report feed.
- All retests run in disposable environments. Both browser jobs must succeed
  before the workflow may publish a draft PR targeting the QA branch only.
- A verified candidate is not a deployed correction. No automated merge.

## Future CI intake and optional Seer

The modified ERP maintenance triage workflow adds the two trusted QA workflows
and uses known check categories, not raw logs. As a workflow_run listener it
must be reviewed and integrated into the default branch to receive future
events; this QA branch does not activate it for main.

Optional Sentry transport is disabled by default. After confirming Seer plan,
usage limits and organizational privacy approval, set the repository variable
INFIT_QA_SEER_ENABLED=true and secret INFIT_QA_SENTRY_DSN to the existing
project's public client DSN (not a management token). Configure the secret in
GitHub Actions settings, never commit it. The transport accepts only the
reviewed EU project, posts an explicitly synthetic QA event, sends no raw
logs, credentials, customer data, or fabricated stack traces, and does not
invoke Seer directly or request a deployment. Confirm actual Sentry receipt,
Seer eligibility, a draft PR and independent CI before describing arbitrary
AI correction as operational. Unknown failures remain open for investigation.
Turn the variable off to stop transport. No paid subscription was purchased.

## Founder counters

The founder panel recognizes the fixed QA incident format and separates
detected test failures, waiting for retest, verified retests and cases needing
investigation. These are reported test-case counts, not unique customer bugs.
A passed retest does not certify a production deployment.

Production release remains behind existing founder review and environment gates.
Do not merge the QA lab branch into main wholesale; isolate reviewed
maintenance changes and run the complete release gate.
