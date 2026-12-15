# SaaS production development checkpoint

Scope: founder-managed construction and fit-out ERP, initially ten companies.
Planned introductory price: AED 399/company/month, ASP fees separate.
This is a proposal, not an active billing plan or a launch authorization.

## Current engineering checkpoint

- M18 canonical MFA recovery migration replay and application validation passed
  in runs 49567582548 and 49567582742. Hosted scanner, actual backup/restore,
  hosted authentication acceptance, dedicated alerts and independent review
  remain release gates in M18_OPERATIONS_RUNBOOK.md.
- M21 candidate: scripts/m21_controlled_onboarding_candidate.sql implements
  a trusted database-operator-only atomic company, member and access grant.
  Explicit confirmed Auth identity required. Request replay never creates
  another company or restores revoked access. Existing ERP identities require
  separate review. No public signup, service-role RPC or production migration.
  scripts/m21_onboarding_http_test.py tests concurrent requests and signed
  token isolation on disposable local Supabase. CI results must be verified.
- Standalone lib/demo_main.dart compiles the legacy fictional design preview
  without initializing live Supabase. CI checks the resulting bundle for
  accidental hosted backend markers. This is not yet the complete live ERP
  feature set. Browser/network testing, updated demo UX and employer branding
  approval are required before publishing.

## Next engineering sequence

1. Finish M21 signed-token and replay verification, trusted invite delivery,
   owner lifecycle, scoped member invitations and permissions. No public
   signup or automatic account approval.
2. M22: server-authoritative subscription state, fixed AED integer-fils
   amounts, trial/paid/expired access rules, verified payment webhook events,
   dedupe, reconciliation, grace periods, and non-destructive expiry handling.
   Existing internal companies must not be unexpectedly gated. No billing
   provider account or live charges without approval.
3. M23: separate privileged operator workspace, least-privilege support,
   audit trails and customer controls. Never add cross-tenant data access to
   ordinary company admins.
4. Verify production hosting and sanitized error reporting, complete M18
   operational gates, final manual workflow acceptance, ASP commercial and
   live release approval, legal/licensing and software ownership.
5. Demonstrate using fictional data, validate interest, obtain the necessary
   licence and production approvals, then onboard paying companies.

## Cost approval

Development uses existing GitHub/Supabase resources. No paid upgrade or
hosting purchase authorized by this checkpoint. Before any paid commitment,
present provider, purpose, quoted cost, free alternative, and whether it is
essential to launch. Private malware scanning, external object backups,
production email and billing remain external integrations. Never put
credentials, backups, customer data or financial logs in this repository.

All new work stays on main; unaccepted code remains inactive. No live
customer onboarding, payment charging, or release of live e-invoicing solely
because a CI run passes.
