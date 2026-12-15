# M21 — Controlled customer onboarding and team access

Scope: first ten companies, founder-managed activation; no self-service signup.
The ERP supports administrators and a limited read-only project viewer role.
Do not grant administrator access to employees who need only project status.
Further departmental editing roles and the operator dashboard remain follow-on work.

## Company activation (deployed foundation)

Migration 20261215160300_m21_controlled_tenant_onboarding implements a
postgres-only, non-exposed, transactional provisioning function. The original
candidate passed disposable signed-token integration run 49574449085.
Hosted post-deployment checks showed the original two companies and one member,
zero onboarding requests, RLS enabled on the new private table, and zero
anon/authenticated/service_role function or table grants.

After legal and M18 hosted release acceptance:
1. Verify the customer and authorized owner; obtain explicit approval and
   record the commercial agreement privately. Never use the original internal
   companies as customer test tenants.
2. Use the trusted Supabase Auth Dashboard invitation flow. Verify configured
   site URL, exact redirect allowlist, production SMTP delivery and expiry.
   Never send passwords or invitation tokens to chat, Git or logs.
3. Customer verifies email and sets a password. The gated Flutter
   ERP_INVITE_SETUP build option offers password setup to a confirmed
   unprovisioned Auth session; it does not authorize any data access.
   Keep this option disabled in hosted builds until the invite flow is accepted.
4. The operator checks the verified identity and uses the private
   provision_erp_tenant(request UUID, owner UUID, legal name, short name,
   owner display name) function from a trusted database context. Use a fresh
   request identifier for a new company and the same request for retries.
   Do not manually assign a new customer to IDs 1 or 2.
5. Confirm the new user sees only the assigned company. Configure verified
   business details, document numbering, PDF branding and opening balances
   with customer approval. No real tax invoices before appropriate acceptance.

## Team access (deployed operator-only foundation)

Local integration run 49584279332 passed the real Auth invitation and team lifecycle tests. Hosted migration 20261215160943_m21_controlled_team_lifecycle was applied and checked: two original companies, one member, no team records or commands, both private tables RLS-enabled and no client execution grants. Canonical migration replay and onboarding/team signed-token tests passed in run 49585873594 and again in 49586777818.

The operator must independently verify approval from the registered,
active owner. The team function is not an owner-facing API and cannot
authenticate a consent request on its own. After a verified new Auth invite,
manage_erp_team_member permits add, suspend and reactivate for explicitly
managed team administrators only. Revision checks prevent stale commands;
request replay never restores previously removed access. The original
owner cannot be suspended through this function. Old sessions remain denied
after reactivation; fresh login is required.

Do not use a team admin as a read-only or limited role. Do not add a user
already belonging to another ERP tenant. Existing internal users and
companies are excluded from this controlled team workflow.

## Limited project viewer (deployed backend)

Migration 20261215163705_m21_limited_project_viewer passed signed-token tests
in run 49590865106. Operator-managed add, suspend and reactivate commands
are revisioned and replay-safe. Viewer accounts receive no ordinary ERP
membership or company access grants; a fixed own-workspace endpoint returns
only project number, name and status (up to 500 company projects). Direct
finance, customer, project-table, administrative and cross-company access
is denied; subscription expiry and billing review restrict the viewer too.
Existing sessions remain revoked after reactivation. An ordinary onboarding
or team command cannot escalate a viewer to admin.

The restricted Flutter workspace is enabled in current source after backend
deployment. Final canonical replay and latest app build must be checked.
This is one narrow employee role, not a general permission editor or
per-project assignment system. Hosted viewer count remains zero.

## Acceptance and cost gate

- Core M21 engineering acceptance passed: database runs 49585873594 and 49586777818; Flutter run 49585645044 passed analysis, widget tests, PDF checks, web, Windows and demo builds.
- M22 now requires an explicitly authorized trial or paid period for newly managed tenants. The canonical M21 regression exercising that transition passed in run 49588459087 and 49590865106.
- Verify hosted email delivery, invitation links and redirects with a
  synthetic account only after a dedicated test environment is approved.
- Do not invite real customers, enable public signup, purchase services,
  or create subscriptions until separately approved.
- Operator dashboard, additional departmental roles, billing and owner-transfer/exit
  procedures remain separate work. No provider fees incurred by this code.
