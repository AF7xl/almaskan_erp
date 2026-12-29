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

## Live provider verification and follow-up (2026-12-28)

The dedicated Pages project now exists and is protected by Cloudflare Access.
Its canonical branch is `main` (Cloudflare's project-local branch label, NOT
an authorization to deploy the ERP production environment). The adapter pins
that actual label and the exact dedicated project; tests reject a foreign
project or mismatched deployment branch before mutation.

The dashboard-only synthetic rehearsal restored the exact baseline deployment
`4a050c85-f061-4eb4-8697-380a17b28408` after observing unhealthy deployment
`44944d58-adf0-40fd-a38e-0a31e3fb5bd9`. The hosted baseline is a synthetic
health fixture, not the manifest-bearing ERP bundle needed by the adapter.
Do not use that fixture as an authenticated ERP release baseline. Seed a
verified, isolated, manifest-bearing test bundle before the real adapter test.

For Seer, the owner-run `python scripts/m62_seer.py ISSUE_ID --start` requests
code generation, returns a numeric run ID, and stops short of opening a PR.
For a synthetic issue independently confirmed to contain no customer data,
use `python scripts/m62_seer.py ISSUE_ID --verify-run-id RUN_ID` to confirm
that the exact run completed with nonempty generated changes in the expected
repository. Unknown response shape, stale runs, foreign repository, or no
changes are not a pass. A generated proposal is still subject to independent
reproduction and regression retesting. Tokens are entered using a hidden
local prompt; never paste them into chat or commit them to the repository.

Pages Edit is account-scoped, not a project-isolated credential. For live
verification only, require explicit owner approval for a temporary limited-life
credential and revoke it after testing. Also require a service credential whose
Access policy applies only to the dedicated staging hostnames, no shared-policy
change. Do not store a broad Pages token in untrusted PR jobs. For ongoing
activation, use a separately protected staging-only deployment boundary rather
than leave an unrestricted long-lived token on the QA branch.

Live Sentry generation and live automated Pages adapter execution remain
unverified; no merge or production activation is authorized by these tests.

## 2026-12-29: owner-run isolated live provider rehearsal

Live Sentry intake, AI-generated draft PR and independent exact-commit regression passed (see PR #24 conversation). Unattended production repair remains disabled.

Cloudflare maintenance application inventory confirms its exact canonical and wildcard aliases and shared human-login policy. **Do not edit that shared policy.** Create a separate temporary Access service token and a dedicated Service Auth policy attached only to the maintenance application. Use the shortest available lifetime, and revoke the token after testing. The account-level Pages Write/Edit token must be temporary, limited to the existing account, and revoked afterwards. Do not store either token in GitHub, chat, commands, files or Sentry. No paid plan is required by this script. The existing GitHub test environment lacks a required reviewer gate, so an owner-local interactive run is the credential boundary.

On the owner's trusted local machine, in a clean checkout of this exact reviewed QA branch, with a reviewed official Wrangler executable installed, run:

```
python scripts/m63_owner_live_rehearsal.py --wrangler /absolute/path/to/wrangler
````

Use the absolute path returned by the local shell; on Windows prefer WSL with Wrangler installed locally. The script prompts without echo for the Pages token, service token ID and service token secret. Confirm only after verifying the isolated policy and exclusive ownership of all deployments. The script pins the account, project, Access team and known original deployment, checks anonymous denial and authenticated baseline bytes, seeds manifest-bearing synthetic fixtures, tests genuine API upload and rollback of an unhealthy and healthy candidate, and restores the original exact deployment. Unknown active identity prevents any guessed rollback. The test deliberately does not call the production acceptance transaction with fabricated CI evidence. The fixture is not an ERP release. Revoke credentials after the command completes or fails, and remove the dedicated temporary policy from the maintenance application. Return only the sanitized result JSON. No production activation, merge or unattended writer is authorized.

Local fake-provider acceptance passed 13 tests (including original restoration, premature public exposure rejection and unknown-deployment fail-closed). The authenticated index check now uses the canonical root route because Pages redirects HTML paths. The external live run is still required before closing provider verification.

## Windows owner transport follow-up (2026-12-29)

Owner's direct PowerShell/.NET request returned HTTP 200 on the canonical root,
canonical health endpoint, and original immutable deployment root after renewal
of the temporary service token. The preceding Python authenticated preflight
still failed; the exact cause (input or HTTP client) has not been established.
The new opt-in `scripts/m63_windows_live.ps1` launcher uses the same Windows
Read-Host and HttpClient mechanism. It preserves the original account/project,
owner lock, anonymous denial, authenticated SHA-256, identity and rollback
checks by calling the existing rehearsal. Only hosted GETs use .NET; the Pages
API and pinned Wrangler transport are unchanged. The local launcher explicitly
requires the owner's verification phrase; credentials travel in memory over
anonymous child-process stdin pipes (not argv, files, GitHub or environment).
Anonymous child requests receive no credentials. The worker uses the Windows
system HTTP configuration, normal certificate validation, no redirects or
cookies, bounded response hashing, and an exact dedicated origin/path list.
The original interactive Python runner remains unchanged.

Run from the clean owner maintenance checkout, not the ERP working tree:

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\scripts\m63_windows_live.ps1
```

RemoteSigned is process-only here, not a persistent Windows security change;
organization policies remain in force. If blocked, do not bypass the policy.
The launcher uses the existing pinned Wrangler install and generates a unique
report filename. On failure, inspect the report; do not retry an uncertain
mutation. Revoke both temporary credentials and detach only the dedicated
Service Auth policy after testing. The Python transport contract is covered by
mocked tests; this new Windows launcher has not yet run in the owner's Windows
environment. HTTP 200 from the independent check is not live release evidence.

## Hosted readiness follow-up (2026-12-29)

The Windows run confirmed original preflight and uploaded a synthetic seed but
stopped before recording seed health. The owner's subsequent read-only check
confirmed anonymous denial on all five paths of immutable seed
`621f134e-edbc-448f-bd0c-f7634e92979f`, matching authenticated manifest and
file hashes, the healthy marker, and matching authenticated roots of restored
original `4a050c85-f061-4eb4-8697-380a17b28408` and canonical origin.
This proves the seed and restored original were healthy at inspection, not
the reason for the earlier exception. A hosted readiness delay is plausible.

Owner-only hosted readiness checks now allow up to three read-only retries
(3, 5 and 10 second waits) for authenticated transient HTTP 404/502/503/504
or mismatched bytes while the known deployment is still active. Every attempt
checks anonymous denial across all expected origins; authorization failure,
unknown identity or public access is not retried. No upload or rollback is
retried. The original preflight remains strict. Restoration must match the
original hashes. The semantic check requires the actual expected marker bytes
and status 200, so an HTTP failure cannot count as a deliberately unhealthy
candidate. Result JSON records the rehearsal stage and restoration evidence.
The full live candidate/rollback cycle remains unverified until a fresh
owner-authorized isolated rehearsal passes. No production activation.

## Live provider verification result — PASS (2026-12-29)

Owner-reported result file: `m63-live-windows-608afa5705a541f487b91a39ef6d04b2.json`.
Rehearsal code commit: `7e4801c87cbb6aa5bfef2dfd5a872c2a4f66dd13`.
The owner supplied the complete sanitized report; this entry records that
evidence, not an independently executed cloud test. Scope:
`synthetic_live_provider_only`, transport `windows_dotnet`, project
`infitbooks-maintenance-staging`, `pass: true`, `stage: complete`,
`production_activation: false`.

| Check | Result |
| --- | --- |
| Original preflight | PASS |
| Manifest-bearing seed | PASS: a9c311e6-9e47-4195-ad35-9bc0871ecd56 |
| Deliberately unhealthy candidate | PASS: 536bf743-8c00-4ed8-af54-2116b32f1976 |
| Unhealthy candidate rollback to seed | PASS |
| Healthy candidate promotion | PASS: 33ab89a9-0e1e-4447-b640-c4edcccb2f63 |
| Healthy candidate rollback to seed | PASS |
| Original restoration and exact root hashes | PASS: 4a050c85-f061-4eb4-8697-380a17b28408 |

Two authenticated canonical-host 200/hash mismatches were observed during
this run. The bounded readiness retries resolved them and all final checks
passed. This confirms transient hosted byte readiness in this rehearsal;
it does not retrospectively prove the precise cause of every previous failure.
The 29 updated M63 local tests passed before the owner run.

Development acceptance: M62 synthetic live AI proposal and independent
regression retesting previously passed; M63 synthetic hosted deployment
and automatic exact-target rollback now passed; M64 trusted acceptance
and local end-to-end rehearsal previously passed, and the isolated live
provider rehearsal is now complete. The remaining production activation
gates are separate: review and merge the dependent QA changes, confirm
current trusted CI/release evidence, provide a protected staging-only
single-writer credential boundary, and obtain founder release approval.
No automatic repair of arbitrary defects, unattended production deployment
or customer-data release is claimed. Temporary Pages and Access credentials
must be revoked and only the dedicated temporary Service Auth policy detached.
Credential cleanup is awaiting owner confirmation; no repeat live run is needed
for this evidence.
