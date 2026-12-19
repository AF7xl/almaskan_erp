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

Provision a distinct approved staging and production project (no existing
internal ERP or website project). Only the staging project's public key is
used in the client; the production ref must be distinct. Confirm project
ownership, selected plan and costs before provisioning. A release bundle
does not deploy or modify a database.

From a clean checkout of the approved feature revision:

```powershell
$env:INFIT_APPROVED_COMMIT = git rev-parse HEAD
$env:INFIT_STAGING_REF = Read-Host 'Approved staging project ref'
$env:INFIT_PRODUCTION_REF = Read-Host 'Approved separate production project ref'
$env:INFIT_STAGING_PUBLIC_KEY = Read-Host 'Staging publishable key'
# Optional: provide the separate staging Sentry public DSN.
python scripts/m25_build_staging.py
```

The command refuses mismatched revisions, dirty checkouts, existing build/web,
internal or reused project refs, and non-publishable keys. It binds the Flutter
target to staging, prepares headers and a hash manifest, and verifies the
bundle. It does not prove the chosen refs belong to the right project, that
the key belongs to staging, that server gates are closed or that hosted
access/authentication works. Do not deploy until those checks are complete.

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
