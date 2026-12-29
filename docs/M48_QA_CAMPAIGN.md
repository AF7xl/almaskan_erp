# M48 QA campaign — launch-readiness test record

Baseline: 204265b9260e405259e240e79c1d0440e6c8a932 (M47).
All four existing baseline CI workflows completed successfully. This is not a launch sign-off.

## New campaign
- Run 51054719657: smoke (2 companies, 8 projects), then 50 separate approved synthetic companies on one disposable Supabase database.
- Per company: 10 customers, 10 projects per customer, one estimate, quote, received LPO, tax invoice, allocated receipt and material expense per project, one customer statement per customer, one company report.
- Independent expected values for cost, markup, VAT, balance, expense, statements and company billed net.
- Test cross-company reads for each project and concurrent workflows with 10 workers; final 50 identity read burst. Seed identities are preconfirmed local synthetic accounts; real email confirmation is covered separately by M32.
- Track each tenant's checks, counts, first failing operation and safe diagnostic. Smoke failure blocks the large run. No remote database, production or provider credentials. No real Wafeq delivery, FTA report or payment.
- Offline Wafeq and Stripe contract regression ran independently. This cannot certify provider live behavior or actual checkout.
- Source wording review supplements (not replaces) visual/browser task acceptance. Other existing CI covers invoice correction, partial billing, PDF generation, file access/roles and various edge cases; not every feature is exercised at the 5,000-record scale.

## Initial confirmed source-level UX findings
| ID | Severity | Evidence | Recommended wording/design |
| --- | --- | --- | --- |
| QA-UX-01 | Medium | lib/wafeq_sandbox_connection.dart:747, 753–764 exposes signed sandbox notifications and XML verification terms | Show delivery and invoice-details status in customer language. Preserve provider evidence in expandable support details. |
| QA-UX-02 | Medium | lib/einvoicing_workspace.dart:211–217 shows authorization, read/write permissions, API labels and raw UTC timestamp in connection summary | Use plain-language connection status, capability and formatted UAE local time. Keep permission details available for support. |
| QA-UX-03 | Low | lib/wafeq_sandbox_connection.dart:745–751 displays raw provider status codes | Map known provider values to readable statuses; unknown values must remain clearly unverified. |

These findings are source-confirmed, not browser-reproduced. Do not claim defects have been corrected. Verify visual reachability and expected states during staging browser acceptance.

## Completion gate
Use the run's artifact reports and job logs. Record actual executed totals and failures, not intended counts. Keep the QA branch separate. No production deployment or real payment/tax transmission authorized.
