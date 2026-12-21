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
