# M62–M64 development: autonomous maintenance

M61 remains in place. This draft adds a novel-defect solver, provider proposal
intake, exact-release transaction and a synthetic end-to-end Flutter rehearsal.
No default-branch merge, hosting deployment, credentials, or database writes.

## M62 new issues

Existing Sentry Seer automation is the AI proposal source. Its official API
supports root cause, solution, and code generation; the local owner-run adapter
`scripts/m62_seer.py ISSUE_ID --start` requests code changes for an independently
verified unresolved InfitBooks issue using a temporary scoped token. It may
consume Seer usage and process issue context; the founder must authorize that
and verify privacy settings. No new paid service or automatic retry. The
read-only mode inspects state without revealing provider payloads. See
https://docs.sentry.io/api/seer/start-seer-issue-fix/ .

The trusted-base pull request listener evaluates every proposal (AI or human
is not trusted based on author alone). It retrieves only GitHub metadata and
the two exact theme file revisions. It does not check out or execute proposals,
grant approval, publish, or merge. An unknown or stale path is blocked or
routed to review. A candidate is eligible for **retesting**, not merging.

The independent numerical invariant solver generates a minimal safe repair
for any single out-of-range supported presentation value, without a stored
bad-value recipe. It is not an AI model, and cannot repair arbitrary logic.
The fixture uses a novel SHA-derived defect in the actual ERP theme; no
customer records or business changes. The unchanged Dart test must fail before
the correction and pass after it in native and Chrome, alongside the prior
e-invoice practice test. A generated candidate exists only in disposable CI.

## M63/M64 release boundary

The staging transaction binds baseline and candidate revision/digest to
evidence and explicit authorization; rejects stale baseline, missing checks,
unexpected active revision, and tampered bundle. It verifies actual current
release and health before/after; rolls back only the known candidate to the
known healthy baseline. Failed rollback requires intervention. The local
adapter exclusively locks and atomically switches immutable demo bundles.
The workflow builds actual Flutter preview assets before and after correction;
checks exact served file hashes over loopback; injects a missing-route health
failure and verifies rollback; then promotes the healthy candidate.

This is not a Cloudflare promotion or rollback. Cloudflare Pages rollback
applies to a project's production deployment (even for a private staging
project); a project-specific trusted adapter and separate access-controlled
staging configuration are prerequisites. See
https://developers.cloudflare.com/pages/configuration/rollbacks/ .
No hosting credentials are available in the rehearsal. Do not treat a JSON
fixture approval or synthetic evidence as live authorization. Before enabling
live automation require verified separate staging origins, authenticated and
anonymous checks, exact provider deployment identity, a reviewed immutable
artifact from trusted CI, protected environment, approved deployment/rollback
test, and independent founder approval for sensitive changes. No general
AI-generated correction, live Seer-created PR, unattended merge, or production
activation is claimed until independently exercised.
