# M29 — backend incident detection (candidate, disabled by default)

The Flutter client already reports selected errors. The four Wafeq Edge
Functions now also have a minimal opt-in Sentry reporter. It emits only fixed
component/operation/reason categories, environment, exact release and a random
event ID. For the sandbox connection, existing sanitized diagnostics are mapped
to fixed categories. No request, response, stack trace, error message, OAuth
credential, document or customer field is forwarded. In the tracking worker,
only authenticated work failures and unconfirmed completions report, not an idle
queue, locked worker or unauthorized caller. The webhook reports storage
failures only after signature verification. No invoice, status, access or retry
rules are changed. The existing live submission locks remain unchanged.

The reporter sends a minimal Sentry envelope directly to a validated Sentry Cloud
ingestion origin, does not follow redirects or send cookies, and uses a bounded
background task via EdgeRuntime.waitUntil when available. Reporting never blocks
a business response. A per-instance cap of ten reports per minute, two pending
sends, one-minute duplicate suppression and a pause after HTTP 429 reduce noise.
These are **not organization-wide spending limits**: multiple Edge isolates can
each have their own budget. Configure account quota and Seer spending controls
separately. Delivery is best effort, not a durable incident ledger.

## Staging activation (not performed by this change)

Only after approval and private staging deployment, supply these settings in the
staging project's Edge Function secrets (never in source control or browser):

- ERP_EDGE_MONITORING_ENABLED=true
- ERP_EDGE_SENTRY_DSN: approved staging backend Sentry client DSN (not an auth token)
- ERP_EDGE_MONITORING_ENV=staging
- ERP_EDGE_MONITORING_RELEASE=infitbooks@ followed by the deployed full 40-character commit.

Use an independently approved production DSN and environment for production.
Missing or malformed settings disable reporting. To disable, turn off the flag
and redeploy if needed. No Sentry purchase or quota change is required to run
the offline fixtures.

Confirm the actual staged Edge runtime can resolve the shared module, emit a
sanitized event from a controlled synthetic failure, receive a Sentry email
alert and group repeated failures. If telemetry fails, customer operations must
still return their normal status. Do not make a real fiscal submission to
trigger a test. Inspect the event payload and verify no financial/identity data
was transmitted. Keep test and production monitoring separate. This is not
coverage of every caught provider outcome, database outage, startup crash or
silent calculation failure. Hosted uptime, actual event delivery and Seer
automatic PR creation remain separate acceptance gates.

## Offline tests

`node --test supabase/functions/_shared/edge_incident_test.mjs supabase/functions/wafeq-live-tracking-worker/worker_test.mjs`

CI also runs all existing e-invoice workflow fixtures; the maintenance reporter
now recognizes failures in the latest billing and backend checks. No backend
credentials, actual Sentry event, hosted migration or deployment is used by these
tests.

Protocol and runtime references:
- https://develop.sentry.dev/sdk/foundations/envelopes/
- https://supabase.com/docs/guides/functions/background-tasks
