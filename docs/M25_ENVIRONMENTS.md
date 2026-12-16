# M25.1 — Environment isolation and hosting preparation

## Existing resources and decision

The connected Supabase organization contains two active projects:
- almaskan_erp (existing internal ERP; retain without data migration or reset).
- al-maskan-website (separate website; never use for ERP).

The existing ERP has actual internal company data. Commercial production
and staging must use separate new approved projects, not the website or
existing internal database. No new project created, no plan upgrade,
no cloud resource purchased and no customer data copied. The separate
hosted projects are still a provisioning and cost-approval gate.

## Build configuration

lib/erp_environment.dart validates explicit environment selection.
- Default or ERP_ENV=internal preserves the existing internal app.
- ERP_ENV=local (legacy ERP_TEST=true supported) accepts only HTTP loopback
  port 54321 and a publishable key or local anon JWT, never service_role.
- ERP_ENV=staging requires HTTPS, an explicitly approved project ref,
  publishable key and a different production ref. Shows a staging banner.
- ERP_ENV=production requires the same controls in reverse. Neither hosted
  target may use the current internal or website project ref.
- ERP_ENV=demo and legacy ERP_DEMO=true select an offline demo; the public
  website must build lib/demo_main.dart separately, not the live entrypoint.
- ERP_OPERATOR_CONSOLE=true builds the separate MFA-enforced operator
  workspace, not a customer feature. It cannot be combined with demo.

Hosted build inputs: ERP_BACKEND_URL, ERP_BACKEND_PUBLIC_KEY,
ERP_PROJECT_REF and ERP_OTHER_HOSTED_REF. Only public client keys in
Flutter. Do not commit actual configuration files or server credentials.
These are build safeguards; they do not establish server-side isolation,
nor verify a key belongs to the selected project. Confirm actual project
identity, public key, server authorization, separate Auth/Storage/secrets,
migration baseline, disabled integrations and synthetic fixtures before
any hosted build. Do not release default internal builds commercially.

## Release policy

GitHub CI remains read-only with respect to hosted databases. M25.2–3
will select a hosting provider and implement an independently reviewed
approval-based release job using immutable build output and a verified
environment. No automatic schema deployment or hosted writes from ordinary
push CI. GitHub Environment protection and available plan features must
be verified before use; if unavailable, require a deliberate manual
release with commit/test evidence and restricted deployment credentials.

Email and ChatGPT notifications only; WhatsApp removed from scope.
No automatic AI production changes. Runtime diagnostics, uptime checks,
Stripe hosted webhook acceptance, backup/restore and rollback drills
are separate release gates. No actual hosting or domain yet.

## Tests

test/erp_environment_test.dart covers internal compatibility, demo,
loopback-only local, rejected privileged keys, conflicting flags,
distinct hosted refs and wrong/missing target configuration.
Run full Flutter/application CI and inspect actual results.
