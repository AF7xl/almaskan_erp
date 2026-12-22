# M35 launch preparation — inactive pricing candidate

Base: M34 b3f7fbef8f4ffb88fbf238d5f7e2a705295b2d61.
The M32 signup/acceptance and M33 admin validation both passed at that exact
revision (runs 50810190846 and 50810191052). Neither is hosted acceptance.

## Commercial pricing candidate

- Standard AED 399 per company/month (existing exact-price ledger contract).
- Complete AED 449 per company/month (planning only; not available to purchase).
- VAT scenario is an estimate, not an instruction to collect tax.
- Do not assume 100 included documents, an annual plan, proration, or a provider
  price before the written agreement. Never grant live transmission based on
  a pricing display, trial, bank receipt, Stripe redirect or simulated payment.
- Complete requires a separate server-authoritative plan and ASP entitlement,
  secure appointment and onboarding, signed and reconciled provider payments,
  an enforceable usage policy, lifecycle, audit, tests and owner approval.
  Keep exact AED 399 ledger and local Stripe harness unchanged until reviewed.

Founder accounts → Pricing planner: scenario only, not posted transactions.
The model uses integer fils and per-payment estimated fees. The AED 50 upgrade
leaves AED 45.82 for the ASP under the 5% VAT-inclusive and domestic Stripe
scenario, before incremental support/other costs. Compare quotes, not promises.
A negative upgrade contribution does not mean the entire company is loss-making.
Both monthly/annual provider costs and pack purchase rounding matter.

Offline quote review (no keys, network or real payments):
```json
{"term_months":1,"seat_fils_per_term":8900,"credits_per_seat_term":15,"credit_pack_size":100,"credit_pack_fils":3500,"minimum_seats":0,"setup_fils":0,"platform_fils_per_term":0,"credit_pool":true}
```
Save a normalized proposal privately as quote.json. Run:
```
python scripts/m35_asp_quote.py quote.json --companies 10 --documents 100
```
The sample uses illustrative public tariff terms, not negotiated terms.
It assumes the stated credits apply to paid seats, upfront pack sizes, equal
monthly demand and no rollover across terms; confirm with provider. Real
minimums, pooling, seat commitments, refund and cash flow timing need review.
The comparison always returns activation_authorized=false.

## Release gates: do not mark complete from implementation alone

| Gate | Evidence required | Current evidence at baseline |
| --- | --- | --- |
| M35 commercial pricing | Written ASP quote, volume tiers, document policy; founder approves | Pricing candidate, no agreement |
| M36 billing | Server-side multi-plan entitlements; hosted authenticated payment endpoint, durable signed-event worker and reconciled Stripe test checkout/renewal/cancellation/refund/holds | AED 399 exact ledger; isolated fixtures and local sandbox worker, not hosted |
| M37 founder control | Hosted migration, MFA role isolation, reconciled bank/Stripe/ASP costs, secure incident feed | M34 local-only candidate; projected pricing is separate |
| M38 acceptance | Full current revision CI plus authorized browser acceptance and independent financial reconciliation, sandbox provider delivery/status cases | Prior revision M32/M33 CI green; full replacement revision unverified |
| M39 operations | Distinct production project, approved migration/Edge review, auth/storage isolation, malware scanner, verified separate DB/object/config backup restore, release rollback | Private staging anonymous denial observed; production/restore not established |
| M40 commercial | Appropriate license, banking, reviewed terms/privacy/tax, ASP agreement, customer support/offboarding | Owner/provider/adviser evidence required |
| M41 release | Approved exact commit, green full CI, hosted acceptance, release gate, owner approves production; live modes independently authorized | Not authorized |
| M42 launch | Controlled first-customer onboarding | Not started |

No production deployment, new hosted resources, live credentials, charges,
test records in hosted customer databases, provider appointments or legal
representations performed by this candidate.

The exact-main preflight additionally requires the M32 signup/acceptance run.
Full ERP, database and M32 isolated validation are configured on every main
push and the M35 review branch; pricing quote tests are included in application CI.
These workflows contain no hosted deployment steps.
