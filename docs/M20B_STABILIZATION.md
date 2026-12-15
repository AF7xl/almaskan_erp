# M20B — ERP stabilization acceptance

## Baseline and corrections
- Full existing Flutter suite, 35 actual PDF fixture renders, web and Windows build passed for commit d104049209def970be60ea8c7e2cc24f824b5d4b (run 49544947434).
- Canonical database migration replay passed in run 49544877125, including LPO revision match limit, letterhead immutability and M17 production lock baseline. Hosted migration 20261215125501_lpo_revision_reconciliation is deployed and permissions audited.
- Read-only hosted arithmetic/balance audit found zero exceptions in the existing small dataset; no live financial records were modified.
- Corrected document preview/snapshot reading, designer reset/failure handling, stale expense date-range results, dashboard cancelled expense count, wording fallback, recoverable draft version and supplier revision reconciliation.
- Outgoing e-invoice register now fetches company-scoped pages and batches credit lookups. Fifty-row UI pages; 125-row widget test and 1,005-ID batching test passed in run 49545789440. Searches cover loaded history. Loading is deferred until the outgoing tab opens. This is not server-side indexed search or a large-scale performance guarantee.

## Latest automated acceptance
- 1,005 synthetic expense records using signed local JWT, batches of 100 writes and 200 reads, all IDs/amounts reconciled, report delta checked, foreign tenant denied. Runs only against a disposable localhost stack; test added in 9441a32c53bf422d44efd0d2b22fd50799f07e9c. Passed in run 49546340447: 1,005 rows, reconciled integer fils, local elapsed 0.3 seconds (not a production latency benchmark).
- XLSX round-trip test for 1,005 expenses with last-row and numeric total verification. Passed in run 49546396304, including Flutter analysis and both release builds.
- Designer selection failure disables saving until a successful reload.
- Keep e-invoicing production flags locked. No live provider submission for testing.

## Consolidated manual acceptance (test company or disposable local environment only)
1. Sign in and switch between companies; verify distinct projects, customers, numbering, settings and document styles.
2. Create a test project/customer and estimate, convert to a quotation draft, check quantities/rates/discount/VAT, issue/revise/approve. Check supplier and customer LPOs, revise supplier order after matching a test material expense.
3. Test linked and standalone invoice modes, tax percentage invoice, partial/full receipt allocation, outstanding statement, cancellation/correction history; reconcile project and financial report values. Do not create fictitious fiscal documents in a live company solely for testing.
4. Batch-enter test expenses, change date filters, export Excel, verify the totals and that cancelled entries are excluded from active costs.
5. Save a different document style and a valid PNG banner, reopen, export actual sample, test newly issued PDF and compare historical issued copy; check long descriptions and Windows Save As.
6. Verify sandbox/read-only e-invoice register including old invoice search, readiness, company change, revoked connection and error states. No real ASP transmissions.

## Remaining scope
- Final customer-facing copy regression run; manual visual/end-to-end acceptance.
- Realistic concurrent-user and very-large-dataset load/latency measurements, backup/recovery and client version enforcement; do not label application bug-free.
- M18 security hardening and M17 external production acceptance remain separate. Existing older clients must be upgraded before general document designer rollout. Credit note custom formatting is not in the current designer scope.

## Customer-facing polish
- Simplified document designer, estimation, reusable costs, LPO, outgoing e-invoice dashboard, draft review, submission status, and connection errors. Technical diagnostics and essential business restrictions remain available. No permission changes or live provider activity.
- The automated stabilization baseline including large-data checks is green; final wording revision CI and manual acceptance are required before marking M20B closed.
