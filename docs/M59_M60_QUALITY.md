# M59–M60 isolated acceptance
Candidate branch qa/m58-quality-engine. No live service calls, customer data,
credentials, staging changes, auto-repair, merge, or deployment.

## M59 functional and financial correctness
- M58 inventory includes a new 500-case seed-590060 integer-fils regression
  against actual quote/estimate calculation functions, including rounding,
  cost categories, profit, discount and VAT; fixed edge cases are independent.
- Seed 59: two disposable companies, 8 end-to-end project workflows (estimate,
  quote, approval, LPO, tax invoice, receipt, expense, statements and reports).
  Cross-company reads and write/delete attempts are verified; owner records
  must remain intact. Counts are checked against every requested workflow.
- Existing Chrome customer journey runs against disposable Supabase, and must
  finish every one of 16 stages, including narrow viewport and sign-out.
  Separate Chrome component regressions and PDF rendering are required. The two credit PDF byte checks use native packaged assets and a separate real-app Chrome integration driver; only those asset-dependent cases are excluded from the widget-only Chrome harness. A failed browser PDF test still blocks M59.

## M60 provider and multi-company
- Seed 60: 50 synthetic companies, 200 project workflows, 1,200 cross-tenant
  document read checks, 400 cross-company write/delete checks, 50 parallel
  company reads, plus local M57 rollback acceptance of an additional locked
  company, payment entitlement, checkout ownership and owner isolation.
- Local confirmed signup via Mailpit, operator approval and synthetic paid
  fixture; Stripe SDK contract, canonical reconciliation, webhook/replay and
  Wafeq sandbox/live-adapter fixtures and edge type checks. No actual charge,
  Peppol send or external sandbox activation is performed.
- Jobs explicitly restrict execution to the candidate branch and main on this
  repository. Test jobs have read-only token permissions; only a separate
  reporter may open a sanitized GitHub issue. Weekly expanded QA activates
  when merged into the default branch; M58 remains nightly after integration.
- CI must finish successfully at the exact candidate SHA before acceptance.
  Missing or failed evidence is not a pass. Hosted provider sandbox and actual
  account activation remain separate authorized acceptance steps.
