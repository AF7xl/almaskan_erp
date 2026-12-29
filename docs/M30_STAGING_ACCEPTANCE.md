# M30 — hosted staging package and protection acceptance

This is not a release to production. The founder has designated the existing
Al Maskan ERP project as a private synthetic staging candidate. Do not reuse
it as production. Do not connect it to public signup, commercial registration
or live payment/ASP actions. Existing customer/staff access stays unchanged.

## Read-only hosted inspection — 2026-12-21

At the reviewed M29 revision the staging candidate was healthy; the existing
locked-release SQL security audit passed, with no public Storage bucket.
Migration history is a prefix of the 100 repository migrations (96 applied):
the four remaining sandbox migrations are, in order:

- 20261218052726_wafeq_customer_sandbox_documents.sql
- 20261218112006_wafeq_sandbox_compliance_evidence.sql
- 20261218112959_wafeq_sandbox_standalone_practice.sql
- 20261218125100_sandbox_tracking_outcomes.sql

The existing project has stored records and files. The commercial registration
candidate is not installed. The advisor's leaked-password protection warning
remains; do not treat the locked audit as complete password/security acceptance.
Recheck all these facts at execution time. No hosted writes or deployment
were performed during this inspection.

## Backup before staging database updates

Approve and perform the full procedure in M18_OPERATIONS_RUNBOOK.md. Keep a
consistent private copy of database roles, schema, data and Auth, and separately
all Storage object bytes, with hashes and inventory. Back up Edge source and
configuration references privately. Use an approved encrypted location outside
Git; never upload backups/passwords or secret keys to chat or public GitHub.
Freeze affected staging writes while obtaining the consistent backup. Restore
against an isolated compatible PostgreSQL/Supabase environment; never restore
over the source. Reconcile counts, financial totals and object hashes; verify
Auth and disabled integrations. Record the recovery result privately.

Supabase's offline CLI backup workflow (roles, schema and data) is documented
at https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore
and https://supabase.com/docs/guides/self-hosting/restore-from-platform .
Storage bytes are a separate export. A successful dump alone is not a proven
restore. The staging migration changes must wait until backup/restore evidence
and an exact reviewed target are confirmed. Apply only the four pending sandbox
migrations, preserving history, then rerun locked audit and advisors.
Do not apply scripts/m26_registration_candidate.sql to the reused project
under the current approval; a new commercial staging environment is needed
for actual registration there.

## Separate customer and operator staging packages

Use separate clean worktrees of the exact reviewed revision. Keep Flutter
pinned and provide the existing M25 build inputs as private environment
configuration, not committed files. Do not reuse production settings.
For the reused staging project explicitly set
INFIT_EXISTING_STAGING_APPROVED=true; the commercial registration flag stays
false. The reviewed staging public key must belong to that project.

- Customer: `python scripts/m25_build_staging.py`
- Operator: `python scripts/m25_build_staging.py --operator`
- Check customer: `python scripts/m25_verify_web_release.py build/web staging <full-commit>`
- Check operator: `python scripts/m25_verify_web_release.py build/web staging-operator <full-commit>`

The operator target has its own manifest and cannot be substituted for customer,
production or ordinary operator release packages. Both staging builds use full
commit identity for matching Sentry releases. CI compiles the two targets against
fictional public configuration, no uploads or hosted access. Retain verified
packages in restricted storage; no public CI deployment artifacts.

## Access protection and rollback

Configure separate Cloudflare Access protection for both staging origins.
Cloudflare Pages preview protection does not by itself protect every project
domain/custom domain. Inventory all aliases (production Pages domain, preview
aliases, custom domains and provider URLs). Protect every reachable origin or
remove it. Explicitly test paths to bootstrap, JS, service worker, release
manifest and asset inventory before exposing the package. The probe sends no
auth credentials, follows no redirects and rejects unexpected redirects and
success responses:

```powershell
python scripts/m30_private_staging_check.py --access-host <team>.cloudflareaccess.com --origin https://<customer-origin> --origin https://<admin-origin>
```

Repeat --origin for every alias. A 401/403 or exact expected Access login
redirect proves only that anonymous access was denied for the tested paths.
Separately test a logged-in authorized user in each target, actual exact
revision, security headers, UI and database isolation; test an unauthorized
user and verify denied access. The script does not enumerate Cloudflare
aliases and cannot prove policy configuration.

Keep previous reviewed package and recorded rollback target, rehearse rotating
the private site to previous immutable web version and verifying the prior
revision. A rollback of static web files is not a database restore. Never
blindly rollback database migrations. The release manifest and index must
not be cached as immutable. Production and any paid service require separate
owner approval. No actual hosting target or Cloudflare billing change was made.

References:
https://developers.cloudflare.com/pages/configuration/preview-deployments/
https://developers.cloudflare.com/cloudflare-one/access-controls/authenticate-agents/
