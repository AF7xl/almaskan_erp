# M22 — SaaS subscription foundation and release gates

Confirmed gross price AED 399 per company per calendar month, inclusive of VAT when applicable; ASP separate. VAT collection is currently disabled until registration. Amount
39900 integer fils is the initial exact-price ledger contract; tax, discounts,
proration, multi-seat billing, annual plans and provider period anchors need
separate review. Current date arithmetic adds one calendar month to each start
(e.g. Jan 31 to Feb 28, then Mar 28); no promise of fixed end-of-month anchors.

## Deployed
- Migration 20261215161412_m22_subscription_ledger. Integration run
  49585873594 passed amount, isolation, duplicate payment/reference, overlap,
  renewal and date-boundary tests. Hosted readback: RLS enabled, zero client
  grants, zero paid periods, original two companies unchanged.
- Trusted operator records reconciled payments only; no UI/provider can
  create paid periods. No money has been collected.

## Deployed subscription entitlement foundation
- Migration 20261215162123_m22_subscription_entitlements (signed-token integration run 49586777818 passed): one operator-approved 14-day trial,
  seven-day grace after paid period, expiry denial through existing M18
  identity/session gates; managed single-company accounts only, existing
  unmanaged accounts unaffected. Trusted Asia/Dubai date. No record deletion.
- Restricted own-status API, no arbitrary customer/company input.
  Customer subscription screen enabled by default in current source after
  hosted backend deployment. Full app regression run 49588230703 passed before the limited viewer changes. Latest app regression remains pending. UI never grants access.
- Signed-token tests exercise trial, expired reads/writes and storage denial,
  renewal, legacy tenant continuity and revoked session. Review all service
  role Edge Function paths independently; a passing HTTP suite is not
  sufficient to prove every bypass path is closed.
- The proposed trial/grace duration is subject to founder approval. No
  unrestricted trials or account activation. Hosted readback after deployment:
  zero managed tenants, trials and paid periods; two existing companies,
  one member, zero existing members blocked; no anonymous status RPC access.
  Security health remained green with three session policies, 22 audit
  triggers and all live e-invoicing flags locked.
- Migration 20261215163245_m22_billing_review_holds passed signed-token run 49588459087 and is deployed. Append-only operator decisions, scoped revisions and replay checks restrict/reinstate access without deleting records. Hosted hold count is zero; legacy members unaffected.
- Expired customers must have an agreed secure export/offboarding process;
  avoid permanent data loss. Existing signed URLs, in-flight requests and
  worker jobs need separate expiry/revocation assessment.
- scripts/m22_stripe_evidence.py is an offline review-only contract. The
  adapter does NOT verify signatures or call Stripe (offline evidence unit tests passed in application run 49587526468). The separate sandbox harness below does implement SDK verification. A future production endpoint must
  use official SDK with raw body, timestamp tolerance and correct secret;
  retrieve canonical payment in approved account; bind provider customer
  and subscription to trusted tenant record, validate plan/period/currency/
  amount and settlement; durable unique event and invoice receipt, transaction,
  retry/reconciliation, test/live isolation, refund/dispute handling, and
  operator review. Never activate from redirect, client metadata or invoice
  marked paid outside the provider. No live endpoint or customer-facing Checkout is enabled.
  References: https://docs.stripe.com/webhooks and
  https://docs.stripe.com/webhooks/signature.

## Stripe sandbox engineering

scripts/m22_stripe_sandbox.py uses the pinned official Python SDK (17.1.0)
and an explicit API version 2026-11-18.endive. Current nested invoice/line and InvoicePayment references are reconciled; old fixtures retain Acacia compatibility. The operator-only local harness
can create recurring AED 399 test Checkout, verify signed raw webhook bytes
and timestamp, retrieve canonical test invoice/price/subscription evidence,
deduplicate events and invoices in an owner-private SQLite inbox, schedule
test cancellation and issue an explicitly requested matching test refund.
The refund and cancellation operations do not change ERP data. Payment
failure, cancellation and refund/dispute notifications require review.
The test secret-key prefix and provider response mode checks reject live mode.
Run only with a dedicated synthetic test customer and price; do not reuse
customer details or production credentials. The SDK and fixture tests
passed in run 49591344828 and 49591658822. The dedicated Stripe sandbox is now connected. Provider-side API payment, cancellation scheduling and full refund have been verified; the local SDK harness has not yet been connected to that account.

## Automatic Stripe-to-ERP bridge (local sandbox only)

The local bridge now includes scripts/m22_stripe_to_erp_local.sql,
scripts/m22_stripe_to_erp_local.py and scripts/m22_stripe_bridge_http_test.py.
The database function uses a trusted customer/subscription/price binding,
integer AED fils, exact calendar-month dates and one atomic transaction
for paid period, invoice, charge and event identities. Duplicate deliveries
must not extend access. Conflicting references or overlapping/unsupported
periods fail closed. The Python worker independently retrieves the test
customer, price, subscription, invoice, payment intent and charge, requires
an exact captured unrefunded undisputed payment, and converts timestamps
to Dubai dates. It never accepts a company ID supplied by the payment event.

The optional --local-status listener parameter enables automatic posting
after SDK signature verification and durable local receipt. The standalone
bridge can replay the inbox after a failure. The SQL is deliberately outside
supabase/migrations and must never be applied to a hosted/customer database.
No live credentials or actual payment data may be placed in Git or chat.
The signed fixture-to-ERP regression is wired into disposable database CI;
run 49592874527 passed, including atomic activation and duplicate rejection. Provider API responses are mocked in this test, not evidence of a real Stripe network transaction.

No customer-facing hosted Checkout or production webhook worker is enabled.
Production integration still requires a separate reviewed implementation:
mode/account isolation, scoped credentials, trusted binding lifecycle,
durable worker and event queue, real test account acceptance, precise
period-anchor and tax policy, checkout access, and refund/dispute
reconciliation including out-of-order events. Review events do not
automatically reverse a recorded entitlement; use the audited billing
hold process with independently verified evidence. Never release a hold
merely because an old success event arrives. Do not activate live billing
until commercial and security gates are accepted.

## Connected Stripe sandbox acceptance (2026-12-16)

- Verified one active AED 399 monthly price with inclusive tax behavior.
  VAT collection remains off pending actual registration.
- Created a synthetic test-clock customer with no email and a Stripe
  test PaymentMethod. Subscription creation via API produced an active
  subscription, a paid invoice for 39900 fils and a succeeded PaymentIntent.
- Scheduled cancellation at the paid period end and verified the returned
  cancellation flag. Full sandbox refund of 39900 fils returned succeeded
  and was retrieved again. No live funds, real customer or hosted ERP posting.
- Legacy card-token creation was rejected by the current API; the test used
  PaymentMethod instead. The current connected API exposes subscription
  identity under invoice.parent.subscription_details, line price under
  pricing.price_details, line proration under parent.subscription_item_details,
  and payment identity via Invoice Payments. The adapter was upgraded for
  those fields and Stripe SDK 17 serialization. Corrected SDK unit checks
  passed; current-format signed initial/renewal integration is in CI.
  Do not treat mocked provider responses as a real webhook acceptance.
- Test clock advance is not exposed by the currently connected Stripe
  operations (search attempted). The user advanced a separate sandbox test clock to 2027-01-17 02:00 UTC.
  Stripe returned both the initial and automatic renewal invoices as paid,
  each AED 399, zero remaining, mode false. The renewal invoice payment
  links to a succeeded AED 399 PaymentIntent. Next period ends 2027-02-16.
  This verifies actual provider renewal. The current-format local signed
  initial/renewal integration also passed (49742569645, M22 marker before
  later M23 failure). Hosted Checkout completion, actual webhook-to-ERP
  delivery and completed cancellation at clock advancement remain pending.

## Release
Require complete CI and hosted acceptance, licensed business and owner
approval, provider account and commercial terms, tax treatment, secure
checkout and payment/renewal/refund acceptance. Finalize subscription terms,
data export and cancellation. Do not activate billing or customer access
until these gates pass. All development stays on main. No paid services
purchased.
