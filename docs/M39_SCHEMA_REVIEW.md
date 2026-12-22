# M39 commercial schema review and Stripe sandbox catalog

The CI signup job generates a review-only SQL package from M26, M34, M36 and M38, using a filename obtained from the Supabase CLI. It installs that exact SQL into its disposable database before running the signed signup, founder, paid-period and entitlement tests. The artifact is published only if the acceptance step succeeds. The package is **not** a hosted migration, and does not contain M22/M37 synthetic Stripe payment fixtures. Registration defaults to disabled. No live gates are activated. The artifact's manifest pins the exact commit and SHA-256 of its sources and assembled SQL. Review, baseline comparison, backup/restore rehearsal, explicit environment authorization and separate hosted acceptance remain required.

## Verified sandbox catalog (2026-12-21)
The connected `erp sandbox` Stripe account was inspected in test mode. The existing Standard price is AED 399 monthly. A separate Complete product and AED 449 monthly price were created in the same sandbox:
- Standard: `price_1UnBSeBJOi9Cy2YPvsxdDH2u`
- Complete: `price_1Up85wBJOi9Cy2YPy6Qn1n6O`
Both are recurring, AED, monthly, licensed and inclusive-price scenarios. This does not enable Stripe Tax or provide tax-registration evidence. No customer, charge or actual subscription was created.

Local test procedure: use the existing M32/M37 local applicant workflow with the environment variable `STRIPE_TEST_COMPLETE_PRICE_ID` set to the Complete test price and `--plan complete`. Never use live keys. A real sandbox Checkout completion with synthetic card and signed webhook evidence is still required; a successful synthetic ledger fixture is not Stripe provider acceptance. No live price or Wafeq contract was created.

## Commercial blocker
Published Wafeq Platform Start is AED 89 per taxpayer seat monthly excluding VAT, with 15 included document credits. AED 449 is still only a candidate: the AED 50 uplift is less than the published seat fee even before additional documents. Negotiate written platform pricing or obtain owner approval of a different cost model. No automatic ASP purchase, appointment or live transmission.
