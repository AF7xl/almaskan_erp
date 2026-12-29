# Final acceptance — M27 integration rehearsal (not a production authorization)

Freeze feature scope. Perform the following on the reviewed candidate. Do not
use actual taxpayer identities, customer records, live credentials or actual
payment cards. Docker remains local. Reused hosted project is staging only.

## One customer, three local screens

Run these in separate PowerShell terminals from the same clean checkout, in
this order. Docker Desktop, Node, Python and pinned Flutter required.

1. `powershell -ExecutionPolicy Bypass -File scripts/start_preview.ps1 -View admin`
   Wait for the local operator login and pending applicant. Keep passwords and
   the local TOTP enrollment key private. The applicant is a synthetic already
   verified Auth identity with a pending registration request.
2. `powershell -ExecutionPolicy Bypass -File scripts/start_preview.ps1 -View erp -ExistingApplicant`
   Do not use the normal preprovisioned trial account; this option installs the
   local payment fixture if absent and creates no new company.
3. `powershell -ExecutionPolicy Bypass -File scripts/start_preview.ps1 -View website`
   Open the website, click Start free trial, and use the pending applicant login.
   Verify pending status and no workspace access. In the admin console, approve
   the request with a synthetic reference, start the trial, and refresh as the
   same applicant. Confirm no other company is visible.
4. Create synthetic customers, projects, estimates, quotation, revision,
   LPO, invoice, payment allocation, expense and reports. Independently
   reconcile expected totals and check PDFs. Follow ACCEPTANCE_TEST.md.
5. Rehearse paid access using a fourth terminal:
   ```powershell
   $applicant = Read-Host 'Generated local pending applicant email from admin terminal'
   npx --yes supabase@2.118.0 status -o json | python scripts/m27_local_subscription_rehearsal.py --applicant $applicant --confirm-synthetic-payment
   ```
   The command uses only verified loopback Supabase settings, fixed local Docker
   container, a synthetic approved applicant and an immutable test binding.
   It posts a synthetic AED 399 monthly entitlement, not a verified provider
   payment. Exact replay does not add another entitlement; conflicting existing
   binding or unsupported period refuses. It does not enable ASP access.
   Refresh the same applicant; confirm Active and all records retained.
6. Apply and resolve a synthetic admin billing review hold, verify the
   customer's existing session is denied while held and records return after
   resolution. Re-run the payment rehearsal during a hold; it must not release
   the hold. Sign out and check tenant boundaries.

CI now extends the existing M26 registration/financial test with this exact
same-customer paid rehearsal, duplicate replay, hold and recovery checks.
This is not email delivery, real Checkout, or signed webhook acceptance;
the existing M22 signed fixture is a separate check.

## ASP review contract

`scripts/m27_asp_billing_review.py` is an offline synthetic reconciliation
candidate, not a provider adapter, entitlement system or customer charge
engine. It validates normalized evidence scoped to one organization and month,
unique taxpayer/company mapping, unique document and receipt references,
verified settled receipts, refunds, credit packs, wallet balance and overall
cash shortfall. Shared pack cash costs are reported at organization level;
do not treat the cash difference as profit. No activation authorized.
Unit fixtures live in `scripts/test_m27_asp_billing_review.py`; run
`python -m unittest discover -s scripts -p "test_m27_*.py"`.

Production ASP billing model is not selected: confirm direct customer
billing vs organization-paid seats, seat changes/cancellation, usage data/API,
credit pack charges and spending limits, offboarding, data processing and
support terms with Wafeq. Do not hardcode commercial fees, assume provider
purchase APIs, assign a seat, disconnect a taxpayer or alter the business
subscription based on this fixture. The monthly normalized format cannot
yet cover annual seats, rollover corrections, multiple taxpayer identities
per ERP company or real provider export/reconciliation; those need agreement
and validated mappings. No real receipt evidence or customer data belongs
in these files or in Git.

## M28 billing event rehearsal

The durable local Stripe worker and review controls are documented in [M28 billing rehearsal](M28_BILLING_REHEARSAL.md). These are sandbox-only and do not authorize live billing or replace hosted worker implementation.

## M29 backend monitoring

See [M29 backend incident reporting](M29_BACKEND_MONITORING.md). The four Wafeq Edge Functions have opt-in fixed-category telemetry; actual staged delivery, owner email alert, quota protection and automatic Seer repair acceptance remain unverified.

## M30 private staging packages

See [M30 staging acceptance](M30_STAGING_ACCEPTANCE.md) for current hosted migration drift, backup/restore prerequisites, separate customer/operator packages and the anonymous access-denial check. Hosted migration, private deployment and authenticated acceptance remain blocked pending the backup and configuration.

## Remaining acceptance / implementation gates (all must be explicitly verified)

| Gate | Evidence required |
| --- | --- |
| Hosted staging | Restorable DB/Auth/object backup, approved four pending sandbox migrations, matching edge deployment, private hosting, registered test users only |
| Registration | Actual email verification, private hosted redirect, abuse controls, service terms, separate clean commercial project before public signup |
| Billing | Real test Checkout, verified provider payment lifecycle and signed webhook to same test tenant; production worker and binding/reconciliation implementation still required |
| ASP | Provider commercial decision and verified sandbox send, receive, status, duplicate/timeout, reconciliation, mapping, live lock |
| Maintenance | Actual eligible incident automation, PR review/tests and release approval rehearsal; no autonomous merge |
| Security | Full hosted access isolation, malware scanning, recovery and independent review including tax/accounting and commercial requirements |
| Hosting | Private staged browser acceptance and rollback; production project, public website and operator host separated |
| Production | Owner approval, exact reviewed green CI and final deployment plan; no deployment from this rehearsal |

No paid services, hosted writes, new live customer accounts, credentials or
deployment approved here. Do not mark these gates green simply because local
CI passes.
