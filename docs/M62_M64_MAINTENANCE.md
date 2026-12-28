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

## Completion batch: real proposal retesting and Cloudflare provider adapter

The default-branch intake can independently test the narrow eligible candidate
without checking out or executing arbitrary proposed code. It reconstructs
only the verified literal change in the trusted main checkout, proves the
specific regression using machine events, runs native and Chrome checks, then
restores the baseline. It retains exact base/head/digest evidence but grants
no merge or release authorization. Sentry Seer is the AI source; unknown
business logic changes still require technical/founder review.

M63 now includes `m63_cloudflare_staging.py`, a provider adapter for a
**proposed dedicated Direct Upload test project**
`infitbooks-maintenance-staging` (not provisioned). It can use a reviewed
Wrangler binary with a scoped Pages API token, verify Cloudflare's canonical
deployment, require its exact ID and commit, compare authenticated hosted
manifest and core asset SHA-256 values, check anonymous denial, and call the
exact baseline rollback endpoint on an unhealthy known candidate. It refuses
custom domains, Git-integrated projects, Workers/functions or unexpected
deployment identities. No mutation or API credential is invoked by import.
Unit tests exercise the provider contract with a fake Cloudflare backend.

Before any hosted activation: founder must approve creation/selection of that
dedicated project, its staging-only Supabase configuration and isolated Access
service credentials. Verify Access protection covers the canonical URL and
all preview/immutable aliases BEFORE publishing. Restrict write permission
to a single protected runner/job; independently recheck project configuration
and exact trusted candidate CI evidence. The caller must provide the
single-writer lock, immutable original and candidate staging bundles, authentic
approval, and real release evidence to the promotion transaction. Do not pass
synthetic fixture evidence to the hosted adapter. Do not enable automatic
merge or deploy credentials on the QA branch. If a provider upload times out
or the active ID cannot be positively identified, stop for manual
intervention, rather than blindly retrying or rolling back another release.
No automatic hosted workflow dispatch or general-purpose Seer repair has been
verified. This is deliberately not a live activation.

References: https://developers.cloudflare.com/pages/how-to/use-direct-upload-with-continuous-integration/
and https://developers.cloudflare.com/api/pages/deployments/methods/rollback/
and https://developers.cloudflare.com/cloudflare-one/access-controls/service-credentials/service-tokens/ .
