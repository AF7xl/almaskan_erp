# M18 — Operator acceptance and recovery runbook

Status: operational acceptance remains open. This document is public-safe: never commit passwords, connection strings, client data, backups, authenticator seeds or incident evidence.

## Release boundaries

- Continue development on main. Candidate SQL in scripts is not a production migration.
- Keep live ASP submission, credit-note and incoming accounting release gates locked. Keep unrestricted signup disabled.
- Never enroll a production administrator solely to test recovery. Existing sessions and accounting records are not test fixtures.
- Do not introduce paid services or transfer customer files to third-party scanning/storage without owner approval.
- A synthetic passing result is not a hosted production attestation.

## Authentication and MFA recovery

1. Verify strong hosted password settings, recovery email delivery and rate limits in the dashboard. Free-plan leaked-password warning is a known release blocker until the owner approves the plan change or an independently validated compensating control.
2. Use a designated synthetic user with access to a dedicated test tenant only. Confirm no access to companies 1 and 2.
3. Enroll a verified TOTP factor; validate password-only denial on reads, writes, private storage and sensitive RPCs. Verify full access with a successful challenge only within the test tenant.
4. Owner-authorized lost-factor recovery: verify identity out of band, review factor removal, revoke all older ERP sessions, verify old AAL2 and pre-enrollment AAL1 tokens fail, verify a new login succeeds, then reenroll. Confirm unrelated users are unaffected. Never record tokens or codes.
5. If the factor-removal trigger causes Auth errors, stop factor changes and enrollment, preserve cutoff evidence, investigate with restricted logs, and review a targeted rollback with owner. Do not remove cutoff enforcement as a shortcut.
6. Keep the production enrollment gate closed until compatible client rollout, hosted recovery and support workflow are accepted.

## File quarantine rollout

Scope the first rollout to project attachments. Expense files, company assets and issued documents need their own migration/compatibility acceptance; existing archives must remain available under prior restrictions.
- Provision an approved private scanner host with maintained ClamAV signatures and a private Unix socket. No public upload/scan endpoint. Separate worker access from ERP client accounts; use scoped read/write credentials, not the service role embedded in an app.
- A production adapter must bind an immutable source version and company/project path, bound reads to 6 MiB, verify actual bytes, claim jobs durably, use create-only promotion, check tenant/project ownership at commit, verify final hash, and record non-sensitive status.
- Enforce quotas and retention for abandoned uploads, limit retries/concurrency, and distinguish rejected, unavailable, conflict and clean results. Never auto-delete archived originals.
- Test real clean files and an approved harmless AV test signature in an isolated environment, scanner unavailability, cross-tenant access, duplicate/restarted jobs, interrupted promotion, and cleanup. The current synthetic scanner is not sufficient.
- Keep existing upload UI untouched until status UI and worker are ready; then stage a small controlled tenant rollout. Never allow an unscanned file to bypass the quarantine when the new workflow is active. If rollback is required, pause uploads rather than silently reopening bypass.

## Monitoring and incident response

Use scripts/m18_security_health.sql with an owner-authorized read-only execution context and scripts/m18_health_gate.py. No client-facing privileged health RPC.
- Baseline: no exposed tables, anonymous ERP objects or public buckets, 3 restrictive session policies, at least 22 audit triggers, no client audit writes, and live e-invoice release flags false during current development.
- Record a timestamp, aggregate results, and action owner in restricted operations records. A missing or failed report is an alert, not a healthy result.
- The owner's supplementary hourly ChatGPT security watch is not a real-time pager; validate its first run, assign a dedicated alert destination and responsible responder before launch. A new advisor warning/error, exposure drift, or missing audit/session protection requires escalation.
- Exercise a synthetic alert in an isolated system, verify delivery and acknowledgment. Never deliberately expose a live table to test an alert.
- On suspected compromise, stop affected operation, preserve evidence securely, revoke impacted sessions/rotate affected credentials through approved tools, assess tenant and document impact, and document recovery and notification decisions. Never post logs or identifiers to a public issue.

## Full hosted recovery acceptance

The synthetic selected-data and single-file recovery drills are useful but do not establish full backup coverage. The owner must approve a private, isolated restore target, encryption/key custody, and recovery objectives. Recommended initial targets for discussion only: RPO 24 hours, RTO 8 hours.
1. Inventory hosted database backup/retention on the current plan, schemas, Auth account dependencies, storage buckets and objects, migration history, Edge Functions and secret references. Do not assume database snapshots include Storage bytes.
2. Produce a consistent authorized encrypted export and a separately encrypted private Storage export. Capture a private manifest of object paths/versions, byte counts and SHA-256 digests. Keep exports outside Git and public CI artifacts.
3. Validate backup authenticity, encryption access and inventory completeness. Do not expose secrets in logs. Disable all live integrations, emails and submission jobs in the restore target before loading data.
4. Restore database and storage into that isolated target; never overwrite the live database for a drill. Reconcile table counts and business-level totals for quotations, invoices, tax, receipts, balances, expenses and LPOs; verify document versions, object digests and tenant isolation. Check sign-in/recovery using approved synthetic identities.
5. Record elapsed recovery time and oldest recoverable point, compare against approved objectives, and record discrepancies. Repeat until results are verified.
6. Approve rollback and restoration responsibility, cadence, retention and independent review before any commercial rollout.

## Acceptance record (no sensitive data)

For each gate record date, environment, tested revision/migration, test ID, PASS/FAIL, verifier and corrective action. Do not mark M18 closed solely because CI succeeds. Hosted recovery, production scanner, alert delivery, hosted MFA/API smoke tests, password policy and independent security review remain separate gates.
