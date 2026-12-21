# M32 — Isolated signup acceptance (first gate)

The private M30 hosted sites remain on the approved revision. Never enable
public signup or the registration candidate on the existing staging project.
The original ERP accounts are not commercial registrations.

This dedicated CI workflow first tests a real password signup with email
confirmation required. Supabase sends only to the runner's local Mailpit.
The exact synthetic inbox confirmation is redeemed through local Auth; a
password-only login before confirmation must fail. The same applicant then
runs the existing M26/M27 signed-token acceptance suite: approval by a
separate verified MFA operator, explicit trial, business workflows, tenant
isolation, simulated AED 399 paid entitlement, replay, hold and recovery.

The temporary signup configuration is confined to the disposable Actions
runner. The checked-in Supabase configuration stays closed. No service
credentials are sent to hosted systems, no live Stripe charge, production
deployment, customer invitation, ASP activation, migration or billing
configuration is performed. The paid entitlement is a synthetic fixture,
not evidence of real Stripe Checkout.

Remaining gates: evaluate actual CI result; run authenticated browser
registration and operator approval on a clean isolated environment; use an
approved Stripe sandbox catalog with signed webhook delivery and receipt
reconciliation; implement and review a hosted authenticated Checkout route,
durable worker and verified binding before commercial activation. An actual
new hosted commercial test project requires separate owner approval.

## Genuine Stripe local browser rehearsal

For a manually reviewed synthetic applicant in the local admin and ERP
previews (scripts/start_preview.ps1 -View admin; then -View erp
-ExistingApplicant), approve and start the trial first. Do not run
m27_local_subscription_rehearsal.py for this applicant: that is a fake payment.

Use a dedicated restricted Stripe sandbox key, the existing verified AED 399
monthly catalog and a private inbox path outside Git. Install the official
pinned Stripe SDK 17.1.0 and use the Stripe CLI with the same sandbox account.
Before Checkout, start the M28 receiver on port 8766 and forward signed
sandbox events from the Stripe CLI using its webhook secret. Never share
secrets or send real cards. Keep the inbox private and reuse the same path.

In another PowerShell terminal with the onboarding fixture running:

```powershell
npx --yes supabase@2.118.0 status -o json | python scripts/m32_stripe_checkout_local.py checkout --applicant <synthetic-applicant-email> --inbox <private-inbox>
```

The returned URL is Stripe-hosted test Checkout. Use a Stripe test card only.
Its return to the local ERP does not grant access. When the session is paid:

```powershell
npx --yes supabase@2.118.0 status -o json | python scripts/m32_stripe_checkout_local.py bind --applicant <synthetic-applicant-email> --inbox <private-inbox>
npx --yes supabase@2.118.0 status -o json | python scripts/m28_stripe_event_worker.py drain --inbox <private-inbox>
```

Do not drain before the binding is installed. The binder verifies the exact
same reviewed applicant, immutable local owner and Stripe Checkout session,
provider subscription, initial invoice and charge. Only the signed event
worker posts entitlement. Check that the same customer switches to active
and retains their data, with no extra company or duplicate paid period. Drain
again to check replay. Review unrelated events instead of bypassing the
queue. If any attempt is ambiguous or expired, reconcile it manually in
the sandbox; never recreate automatically after the idempotency window.
The new helper is local-only and does not independently prove that a
genuine Stripe Checkout and webhook have been accepted until observed.
