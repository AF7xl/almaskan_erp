# M23 — Founder operations console

Initial scope: first ten companies, a separate operator identity, no access
to customers' business transactions or documents. The normal ERP build does
not enter operator mode. Build the separately distributed console using
`--dart-define=ERP_OPERATOR_CONSOLE=true`; it uses the same Auth gate and
server-side MFA verification, never a secret/service-role key.

## Candidate

- scripts/m23_operations_overview_candidate.sql defines a private operator
  allowlist and requires a fresh valid session, AAL2 and a verified factor.
  An operator cannot be a normal ERP member or limited project viewer.
  Existing tenant provisioning and membership functions reject operator
  identities, including suspended ones.
- The overview returns only managed company names, subscription state,
  access boundaries, active member count, current hold revision and
  aggregate plan/payment figures. It excludes the two legacy companies.
  No customer invoice, expense, bank, payment reference or file details.
  Recorded paid periods are gross ledger totals, not net revenue, cash
  or verified settlements. First 100 companies displayed.
- Audited commands start a one-time approved 14-day trial, open a billing
  review hold or resolve a verified hold. Actor and request UUID, company,
  revision and approval/case reference are recorded atomically. Repeat
  requests cannot repeat effects. No payment posting, provider charge,
  refund, or deletion is possible through this command API.
- lib/operations_page.dart adds summary cards, search, status filters,
  explicit confirmation and a bounded reference field.
- scripts/m23_operations_http_test.py uses real local GoTrue TOTP, denies
  AAL1/ordinary users, checks tenant isolation, stale revisions, replay,
  audit and suspended operator denial. Flutter widget acceptance tests
  cover confirmation and cancellation.

## Release gates

Deployed canonical migration 20261216073107_m23_mfa_operator_console.
Disposable integration run 49743917236 passed the real MFA, isolation,
trial/hold replay and audit checks. Full application run 49743922833
passed analysis, widget tests, PDF, web, Windows and isolated demo builds.
Hosted verification: two RLS-protected private tables, no authenticated
read grant on operator allowlist, no anonymous overview or command execute,
no-session overview denied; operators=0, commands=0, managed=0, paid=0,
existing companies=2, existing ERP members=1. Security advisor has only
expected no-policy informational entries and the known leaked-password
protection warning (paid-plan feature). No operator access enrolled.
No operator is automatically enrolled. Founder must use a separate
confirmed Auth identity, enroll verified MFA and complete hosted recovery
acceptance; a trusted operator grants the allowlist entry independently.
Keep the existing company admin identity separate. Disable operator
access and invalidate sessions on revocation; re-enrollment requires
a separately reviewed recovery process.

Owner invitation/delivery, onboarding and team lifecycle still use the
existing trusted operator procedures. Real renewal posting requires the
verified M22 payment path, not a UI bypass. A full support queue,
secure data export/offboarding, dedicated operator hosting, alerting and
independent security review remain release work. No live customer
activation or billing has been authorized.
