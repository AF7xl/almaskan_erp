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
  hosted backend deployment. Latest full app regression remains pending. UI never grants access.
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
- New billing review hold candidate scripts/m22_billing_hold_candidate.sql
  adds append-only operator decisions, scoped revision and request replay
  checks, and non-destructive access restriction/reinstatement. Candidate
  is not deployed pending signed-token integration CI. It is not a provider
  refund or cancellation operation.
- Expired customers must have an agreed secure export/offboarding process;
  avoid permanent data loss. Existing signed URLs, in-flight requests and
  worker jobs need separate expiry/revocation assessment.
- scripts/m22_stripe_evidence.py is an offline review-only contract. The
  adapter does NOT verify signatures or call Stripe (offline evidence unit tests passed in application run 49587526468). Future endpoint must
  use official SDK with raw body, timestamp tolerance and correct secret;
  retrieve canonical payment in approved account; bind provider customer
  and subscription to trusted tenant record, validate plan/period/currency/
  amount and settlement; durable unique event and invoice receipt, transaction,
  retry/reconciliation, test/live isolation, refund/dispute handling, and
  operator review. Never activate from redirect, client metadata or invoice
  marked paid outside the provider. No live endpoint or Checkout exists yet.
  References: https://docs.stripe.com/webhooks and
  https://docs.stripe.com/webhooks/signature.

## Release
Require complete CI and hosted acceptance, licensed business and owner
approval, provider account and commercial terms, tax treatment, secure
checkout and payment/renewal/refund acceptance. Finalize subscription terms,
data export and cancellation. Do not activate billing or customer access
until these gates pass. All development stays on main. No paid services
purchased.
