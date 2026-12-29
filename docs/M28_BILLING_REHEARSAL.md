# M28 — durable sandbox billing processing

The previous test bridge served a single fixed customer. This worker accepts only
signed direct-account Stripe sandbox receipts and looks up the existing immutable
customer/subscription/price binding in the disposable local database. It persists
only event/resource identifiers, reconciliation states, retry counters and local
company IDs in a private SQLite inbox. It never stores card details or raw events.

## Operator rehearsal

Use a dedicated Stripe sandbox, not live mode. The existing M22 sandbox catalog,
customer, Checkout and independently reviewed local binding procedure still apply.
Use a private folder outside the repository; use a restricted sandbox API key
where possible, and keep keys/webhook signing secrets in the operator's secret
store. No secrets belong in the browser or source.

1. Start the same disposable local Docker stack with the M22 local bridge
   installed. Bind each reviewed sandbox customer and subscription to its own
   test company. Do not guess ownership from metadata or email.
2. Install the pinned Stripe SDK 17.1.0 in an isolated Python environment.
3. Start the local receipt listener:
   `python scripts/m28_stripe_event_worker.py receive --inbox <private-db-path>`
   Forward only the selected sandbox events to
   `http://127.0.0.1:8766/stripe/webhook` using the Stripe CLI sandbox session.
   The listener intentionally cannot receive public or live traffic.
4. In a separate terminal, from the repository root:
   ```powershell
   npx --yes supabase@2.118.0 status -o json | python scripts/m28_stripe_event_worker.py drain --inbox <private-db-path>
   ```
   Replace the placeholder with the same private path. The worker re-retrieves
   the event and its canonical resources; only an exact eligible invoice
   payment may post through the local test ledger. Run drain again after the
   backoff interval when a network error occurs. This is an operator-triggered
   batch, not a deployed scheduled process.
5. `status` returns counts, and `review` returns an operator-private list of
   unresolved event identifiers and associated local company IDs. Review
   unexpected billing events in the Stripe sandbox. `resolve --event <id>
   --reason provider_verified --confirm-reviewed-sandbox` records a review
   disposition only after independent operator verification. It does not
   release an existing ERP billing hold or mark an invoice paid.
6. Verify same-company entitlement, unchanged other-company access, retry after
   interruption and replay. Checkout navigation alone must never grant access.

Supported event groups: invoice paid/payment succeeded, invoice payment failure,
voiding and payment-action-required; Checkout completed and asynchronous success
or failure; subscription creation/update/deletion/pause/resume; charge refunds,
disputes and early fraud warnings. Nonpayment exceptions require review, and
unresolved exceptions pause further automatic posting to the affected customer
(or all customers if not yet attributable). Ordinary bound active subscription
updates are observations, not grants. A full charge refund subsequently makes
the canonical evidence ineligible, even if the review receipt is resolved.

## Boundaries

No production API endpoint, live key, real charge, new provider customer,
self-service checkout button or hosted database migration is enabled here.
SQLite and the local postgres-only function are rehearsal components, not the
production webhook or ledger authorization architecture. A production release
requires an authenticated customer Checkout route, audited immutable binding
creation, restricted worker permissions, durable hosted inbox and scheduler,
provider-account reconciliation (including refunds/disputes), approved access
review policy, alerting, and operational acceptance. Verify applicable tax
registration and catalog price/tax behavior before enabling Stripe Tax or
accepting real payments. Never copy local fixtures into production.

The real SDK signature test and local database CI exercise synthetic evidence
and mock provider retrieval. Separate genuine sandbox checkout and delivery
tests are still required. This worker does not configure or purchase an ASP
seat, change Wafeq billing, or alter production deployment gates.
