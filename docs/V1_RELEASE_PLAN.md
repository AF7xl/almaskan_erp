# InfitBooks v1 — release handover

Do not merge the isolated Seer repair exercise into the ERP development or
release branch. Automated maintenance is a v1 release requirement: detection,
safe recovery, automated diagnosis and a verified proposed-code-fix workflow.
Follow the risk-based maintenance policy below; production rollout is not
enabled until it has been tested and approved. Keep Sentry monitoring enabled
where approved.

## Maintenance acceptance before production

Verify automatic alert routing and Seer investigation, an actual proposed fix
on the isolated lab branch with unchanged regression tests, backend monitoring,
synthetic health probes, invariant checks for financial results, and staging
deployment/rollback. No unrestricted autonomous source changes or deployment.

## Engineering evidence

The feature/einvoicing-mode-workspaces candidate at d275e6a3ae48546be6f6c3ce221f0685c8662149
passed ERP validation and Windows release in GitHub Actions run 50459425951.
This includes Flutter tests, browser image import, PDF checks, release web,
operator and standalone demo builds. These are synthetic checks, not hosted
acceptance or proof of tax compliance. The synthetic staging packaging CI step builds on a fresh detached checkout
with fictional references and a fictional publishable key; it does not run,
publish, or deploy the bundle. The archive manifest checks bytes and target;
it is not a signature. Hosted acceptance and real rollback remain pending.

## One staging build, then one end-to-end acceptance

Owner decision: reuse the existing hosted InfitBooks project (formerly the
internal ERP project) for private staging only, provided its data is
confirmed fictional. Keep local Docker for development. Do not provision a
production project yet; when approved, production must use a new, distinct,
clean project. Never use the legacy project or the website project as
production. No new paid resources or hosted deployments without approval.

Before deploying, confirm the target project in the dashboard, take and
verify a restorable backup (database, Auth, storage and separately protected
configuration), compare migration history to the approved revision, and
review/apply outstanding migrations with explicit hosted-change approval.
Deploy only matching reviewed Edge Functions. Verify live e-invoice and
payment gates are locked, no live credentials are configured, public
registration is disabled server-side, and private hosting access is in place.
A client-side environment flag is not a substitute for backend authorization.

From a clean checkout of the approved feature revision:

```powershell
$env:INFIT_APPROVED_COMMIT = git rev-parse HEAD
$env:INFIT_STAGING_REF = Read-Host 'Approved staging project ref'
$env:INFIT_EXISTING_STAGING_APPROVED = 'true'
Remove-Item Env:INFIT_PRODUCTION_REF -ErrorAction SilentlyContinue
$env:INFIT_STAGING_PUBLIC_KEY = Read-Host 'Staging publishable key'
# Optional: provide the separate staging Sentry public DSN.
python scripts/m25_build_staging.py
```

This explicit opt-in is only for the known existing staging candidate.
For a normal distinct staging project, remove the opt-in and specify a
separate production ref. The reused staging build disables commercial
self-registration; establish and test private operator-controlled test
accounts before accepting onboarding. Do not relax backend isolation to
make onboarding work.

The command refuses mismatched revisions, dirty checkouts, existing build/web,
unapproved internal or reused project refs, and non-publishable keys. It binds
the Flutter target to staging, prepares headers and a hash manifest, and
verifies the bundle. It does not prove project ownership, key ownership,
server gates or hosted access. A release bundle does not deploy or modify a
database. Keep secrets, backup contents and account details out of GitHub
and build artifacts. A local or CI bundle is not hosted acceptance.

| Release gate | Required evidence |
| --- | --- |
| Staging backend | Reviewed migrations, secrets, Auth and storage policies, two isolated companies, private staging access |
| Onboarding and financial flow | One synthetic customer journey: signup, quote, invoice, payment, expense, report, document export; independently reconcile amounts |
| Subscription | Stripe test-mode checkout and signed webhook entitlement; no live charges |
| E-invoicing | Wafeq sandbox validation, submit, status reconciliation and duplicate safeguards; live sends remain locked until appointment, eligibility and provider/tax acceptance |
| Security and recovery | Tenant/role isolation, private files, separate backup and restore drill, monitoring and rollback |
| Production | Approved hosting, commercial and privacy arrangements, review of tax/accounting scope, final candidate and human approval |

Use the detailed gates in RELEASE_GATES.md, ACCEPTANCE_TEST.md and
RECOVERY_RUNBOOK.md. Unsupported live document types remain explicitly
unavailable. Do not claim an end-to-end real transmission or open production
registration without approval. No live provider or payment credentials belong
in the repository or Flutter build. No test data enters an actual business
database.
