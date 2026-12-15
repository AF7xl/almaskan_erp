# M22 — SaaS subscription foundation and release gates

Price proposal AED 399 per company per calendar month, ASP separate. Amount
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

scripts/m22_stripe_sandbox.py uses the pinned official Python SDK (12.5.2)
and an explicit API version 2024-10-28.acacia. The operator-only local harness
can create recurring AED 399 test Checkout, verify signed raw webhook bytes
and timestamp, retrieve canonical test invoice/price/subscription evidence,
deduplicate events and invoices in an owner-private SQLite inbox, schedule
test cancellation and issue an explicitly requested matching test refund.
The refund and cancellation operations do not change ERP data. Payment
failure, cancellation and refund/dispute notifications require review.
The test secret-key prefix and provider response mode checks reject live mode.
Run only with a dedicated synthetic test customer and price; do not reuse
customer details or production credentials. The SDK and fixture tests
passed in run 49591344828 and 49591658822. Actual Stripe network operations
remain untested because no dedicated test account is configured.

The harness is NOT an ERP payment endpoint. There is no automatic transfer
from the local inbox into the production ledger, customer-facing Checkout,
or durable production webhook worker. Production binding, provider settlement
and period reconciliation and activation still require implementation and
acceptance; never claim that sandbox fixtures prove live billing.

## Release
Require complete CI and hosted acceptance, licensed business and owner
approval, provider account and commercial terms, tax treatment, secure
checkout and payment/renewal/refund acceptance. Finalize subscription terms,
data export and cancellation. Do not activate billing or customer access
until these gates pass. All development stays on main. No paid services
purchased.
