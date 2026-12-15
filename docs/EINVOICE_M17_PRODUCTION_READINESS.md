# M17 — Production readiness and compliance

Status: locked engineering candidate; no authority to activate live e-invoicing. Audit date: 2026-12-15. Baseline source commit: 74b658c4f8e405fb3587e5b409a6f2eb9331b969.

## 17.1 Security and release baseline

- M14–16 application and database validation passed at baseline. Hosted migration versions and repository migration filenames match (73 each); this is a version inventory, not a byte-for-byte schema diff.
- Hosted source comparison: wafeq-live-connect v12 (10 deployed files) and wafeq-live-tracking-worker v4 (2 deployed files) matched repository bytes. Sandbox source comparison not completed in this pass.
- Hosted SQL: all seven release switches false, zero live submissions, credit issuances, incoming documents/postings and incoming/outgoing grants. pg_cron not installed. No public storage buckets.
- No public table without RLS, no client-accessible public SECURITY DEFINER functions or non-invoker views, no anonymous ERP RPC/table/column grants. No direct service-role writes on locked live/credit/incoming fiscal tables. Private evidence lacks client access, except intended company/customer profile access and narrow accounting projection of posted credit totals.
- Supabase advisor: 31 informational RLS/no-policy findings on intentionally restricted tables; one WARN: leaked-password protection disabled. Review actual plan/settings and enable when supported; do not bypass the warning with a fabricated pass. https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection
- scripts/audit_locked_release.sql asserts the locked baseline and is executed in CI after transactional fixture rollback. It intentionally fails if a live gate opens; revise with independently approved production-specific invariant tests when activation is authorized.

## Remaining release gates (all must be evidenced, not just marked complete)

17.2 Runtime authorization: design narrow purpose-specific runtime roles/RPC entry points; bind verified identity and current membership/session, test revoked/disabled users, prevent forged service payloads, review every table and column grant. Existing runtime uses service-role credentials; privileged workflow RPCs are still revoked. Don't simply grant all or make definer wrappers public. Establish separate independent review and approval workflows, with real evidence and reviewer identities.

17.3 UAE scope and ASP contract: verify the company's legal/tax scope, actual applicable deadlines and current accredited ASP status; contract, subscription and separate outgoing/inbound consent. Current MoF October 2026 updates include temporary tax-group exclusions, so keep special cases blocked until classified by a competent reviewer. Check actual PINT-AE and provider envelopes, identities, grant scopes, idempotency, receipt, reporting, XML, rejection and revocation behavior. Passing fixtures does not certify compliance. ERP is not an accredited ASP.

17.4 Data durability and privacy: verify hosting and applicable UAE retention/data-location obligations, archival integrity, least privilege, documented retention/deletion, secure backups and a restore drill on an isolated environment. Verify RPO/RTO with actual measurements; keep backup copies private. No production data copied out during this audit.

17.5 Operational reliability: configure secret-gated workers only after explicit approval and least-privilege runtime acceptance; measure queue/scan capacity, monitor failed/uncertain outcomes, missed scheduler runs and provider outages. Never blindly resend. Verify inbound billing consent and scan completeness; persistent unsupported-document handling still needed.

17.6 Financial limitations and reconciliation: supported pilot scope is AED standard-rated quote-linked outgoing invoices, linked standard-rate credit notes, and standard-rate incoming invoices with independently matched evidence. Do not authorize tax groups, special VAT, external historical corrections, contract rebilling, incoming credit notes, unmatched legacy expenses or unsupported documents until explicitly implemented/reviewed. Confirm accounting controls with an authorized accountant. Input VAT review is not an automatic claim or tax filing.

17.7 Controlled release: document independent approval, named company and exact supported scope, rollback owner and kill switches, pilot acceptance criteria, incident contact and training. Production flags remain false and schedules disabled until approved. Disabling release never deletes evidence or reverses legal documents. Real provider tests, charges and transmissions require separate authorization.

## Sources checked

- UAE MoF e-invoicing initiative and legislation: https://mof.gov.ae/en/about-us/initiatives/einvoicing/
- Updated tax-group exclusions: https://mof.gov.ae/en/news/ministry-of-finance-amends-electronic-invoicing-regulations-to-ease-the-burden-on-businesses/
- Updated ASP accreditation framework: https://mof.gov.ae/en/news/ministry-of-finance-issues-decision-on-accreditation-of-einvoicing-service-providers-under-updated-regulatory-framework/
- Wafeq live onboarding: https://wafeq-e-invoicing-asp.readme.io/docs/go-live
- Wafeq authentication: https://wafeq-e-invoicing-asp.readme.io/docs/authentication
- Supabase security: https://supabase.com/docs/guides/security/product-security

## 17.2a — current-session authorization boundary
User-driven live API calls now check the authenticated JWT's current session, active administrator membership, tenant and account state through a boolean-only invoker RPC backed by a narrowly scoped private definer function. No direct client access to auth.sessions or auth.users and no private-schema usage grant. Rechecks at provider preflight, scoped RPC calls and key user-driven mutations; request bodies bounded before parsing. OAuth callback and unattended jobs retain their distinct authorization model. This does not yet implement transaction-level session binding for every future write or enforce MFA/session inactivity settings; remaining runtime role design and independent reviewer workflow must be tested before release. Supabase session reference: https://supabase.com/docs/guides/auth/sessions .

## 17.2b — scope-revocation regression and hosted parity audit (2026-12-15)

- Added local-only HTTP regressions for removing one company grant without affecting the other, disabling membership with a previously issued JWT, invalid company identifiers and modified JWT signatures. Source commit: 53ce38cec68a08b8f29075adce5b735ddef021c4. Do not count these as passed until its database CI run succeeds.
- Read-only hosted audit returned M17_RELEASE_LOCK_SECURITY_BASELINE_PASS. All seven release switches false; no public storage buckets; pg_cron not installed. Hosted migration history contains 74 entries including the current-session boundary.
- Compared deployed source contents with repository: live-connect v13 (10/10), live-tracking-worker v4 (2/2), sandbox-connect v27 (8/8), sandbox-webhook v2 (2/2). All 22 deployed file contents match their repository counterparts; this is not an end-to-end provider acceptance result.
- Security advisor still reports leaked-password protection disabled (one WARN), plus 31 informational intentionally restricted RLS/no-policy findings. Hosting region is ap-northeast-2; legal suitability, backup/restore and retention evidence remain open. No hosted mutations, provider requests or release activation performed during this audit.
- Runtime grants, independent approval, operational recovery/restore, live ASP acceptance and controlled release remain mandatory gates. Do not mark M17 complete on the basis of this audit alone.

## 17.2c — runtime RPC defense and independent-review checks (2026-12-15)

- Commit 53ce38cec68a08b8f29075adce5b735ddef021c4: both ERP validation (including Windows/web) and local database validation succeeded.
- Commit d3795daec0dcf88e3b5146efce66930634aa680c integrates purpose-specific allowlists into the credit, supplier-accounting, incoming and outgoing RPC adapters. Unknown names, mismatched company/user, malformed argument objects and arguments on zero-parameter release flags fail before privileged transport. The E-invoice conversion fixture step succeeded; full CI was not complete when recorded.
- Commit 1fcbe21b5229a685cb3da846a474d880b0c4ab92 adds disposable database tests for revoked independent reviewers and attempted alteration/deletion of review evidence. Full test result pending.
- Commit b83d499472a3ac3addae6b77292950a9f2bf927b extends the release-lock audit to require eight enabled independent-review, fiscal issuance and recovery triggers. Executed the revised audit on the hosted database in a read-only transaction: M17_RELEASE_LOCK_SECURITY_BASELINE_PASS. Local CI pending.
- The new Edge Function source has not been deployed; hosted live-connect remains the previously audited v13 until the new source is reviewed and validated. The earlier 22-file match was against the earlier source baseline, not the new head.
- The application allowlist is defense in depth, not a replacement for transaction-bound identity, least-privilege database roles, independent reviewer onboarding or worker authorization. No RPC privileges or release switches have been opened.

## Release acceptance evidence and recovery checklist

Use a separate non-production environment for rehearsal; never copy customer fiscal documents or credentials into public CI. An operator must record the exact candidate commit, deployment versions, tested scope, timestamp, test results and actual reviewer identity. Missing evidence means NO-GO.

| Gate | Evidence required before approval |
| --- | --- |
| Runtime boundary | Authenticated session bound to each sensitive transaction; scoped database permissions; negative tests for wrong tenant, revoked access and forged actors; independent reviewer can neither self-approve nor modify past approval evidence. |
| ASP/legal | Confirm current accredited ASP, executed customer agreement, actual taxpayer identity, legal classification, applicable timeline, approved inbound/outbound scopes and production provider schema. Record actual independent legal/tax review; do not substitute fixture references. |
| Backup and restore | Determine plan and backup availability; approve retention and hosting location; perform isolated restoration of database, private evidence storage and necessary configuration; reconcile record counts, monetary totals, archived document hashes, references and pending/uncertain jobs. Measure actual recovery time and recovery-point loss. |
| Reliability | Prove duplicate-safe recovery after timeout, provider outage, scheduler failure, and restart; prove alerts reach a named operator; no blind resend of uncertain transmissions. Use synthetic fixtures first; record actual authorized ASP acceptance separately. |
| Accounting | Independently reconcile invoice, VAT, linked credit, incoming expenses, payments and balances using the explicitly supported scope. Unsupported or ambiguous cases stay blocked. |
| Controlled pilot | Record named company, approver, rollback owner, supported document types, incident contact and explicit activation consent. Do not open any live release switch before all prerequisites are met. |

Incident response: stop new transmission and automatic reception at the relevant environment/database gates; preserve fiscal records, approvals, payload fingerprints, receipts and job state. Reconcile uncertain submissions with read-only provider evidence under authorized access; never treat a timeout as proof of rejection. Do not delete or renumber fiscal records to simulate rollback. Resume only after independent review of the incident, restored controls, and explicit release approval.

## 17.5a — bounded provider responses and uncertain-receipt recovery (2026-12-15)

- Commit b83d499472a3ac3addae6b77292950a9f2bf927b: full ERP validation (including Windows and web builds) and disposable local database validation succeeded, including independent-review revocation and immutable evidence tests.
- Commits 7d306c489377128bb2de408b133bfcdfaed5b1c0 through 6591e7513731aaa06e6e35d8c4c08308003b2473 add a streaming 256 KiB provider JSON byte limit, reject invalid UTF-8/JSON and missing bodies, and cancel oversized response streams. Applied to live invoice validation/submission/recovery, credit validation/submission, seller and buyer identity checks, and OAuth token exchange. Inbound document reader and tracking worker already have separate bounded readers.
- Synthetic tests exercise exact byte limits (including multibyte text), malformed/oversized successful HTTP receipts, and read-only reconciliation without another POST. Latest CI pending at recording; do not count as passed before verification.
- Source changes only; no hosted deployment, database privilege changes, ASP calls, scheduling, or release activation. This hardening does not prove actual provider contract compatibility or close the independent reviewer onboarding, transaction-bound runtime authorization, restore drill, monitoring, or production acceptance gates.

## 17.2d — session-bound fiscal register candidate (2026-12-15)

- Prior provider-response regression commit 6591e7513731aaa06e6e35d8c4c08308003b2473: local database validation, e-invoice fixture tests, Flutter analysis and Flutter tests passed; Windows and web builds still running at observation.
- Commit 8635627c8adb34fbbe7db7df30bcbafcda26482c adds scripts/m17_session_bound_register_candidate.sql, a disposable transaction-only implementation for outgoing, credit, incoming and payables register reads. The actor is derived from auth.uid() inside the database transaction, current-session membership and company access are checked, and dispatch is fixed to four read-only operations. There is no caller-supplied actor or arbitrary SQL.
- Commit 2312464c1031bdc4202670ba5bc49cb7807785b6 integrates the candidate into local database CI. Tests cover both companies, disabled membership, unknown dispatch, private schema access and anonymous/service-role execute restrictions. These simulate the PostgREST claim context using synthetic sessions; actual JWT HTTP tests for the new endpoint must precede deployment.
- Commit e517b77a6a8c8286cbed498e27a387889016515c adds locked-state auditing of the four existing service-only register RPCs and verifies that candidate functions have not persisted. Read-only hosted audit returned M17_RELEASE_LOCK_SECURITY_BASELINE_PASS.
- Candidate CI not yet confirmed. No hosted schema/permission changes, provider requests or release activation. Do not confuse this read-only prototype with completion of transaction-bound mutation authorization or least-privilege worker credentials. Next acceptance step: validate the candidate, separate migration and real HTTP regression, then switch the four read paths to user JWTs without removing the old paths until compatibility is verified.

## 17.2e — actual JWT register acceptance candidate (2026-12-15)

- Commit 6591e7513731aaa06e6e35d8c4c08308003b2473: full application validation (including Windows and web release builds) and local database validation passed.
- Commit 2312464c1031bdc4202670ba5bc49cb7807785b6: disposable session-bound register SQL candidate passed its database CI tests; commit e517b77a6a8c8286cbed498e27a387889016515c also passed local database validation and rollback audit.
- Commits c7e9553b308318c91a37677cfb4e718bc3f56a44, 57b0f822e17df44fcb23ae8a7a0ca0eee074ff1a and 4f3373bdf8fe621666bd16c9205c7f46c8ce8140 add real PostgREST signed-JWT tests for the four register types, both tenant directions, actor injection, unsupported operations, old RPC denial, forged signatures, disabled membership and logout. Candidate installation occurs only in disposable CI with cleanup on exit. Test rejects non-local URLs, proxies and redirects; no credentials printed.
- Latest HTTP candidate CI still pending. No migration or deployment to hosted database. No change to old production register paths yet. Transaction-bound mutation authorization, dedicated least-privilege runtime and reviewer onboarding remain separate work.

## 17.5b — operator-only operational diagnostics (2026-12-15)

- Commit bd4be15af89b01f7510f2571e9d4b6aa21cfcb30 adds scripts/m17_operational_snapshot.sql. Read-only aggregate counts cover outgoing tracking/recovery, credit checks and inbound sync: due unleased work, expired leases, failures and uncertain fiscal submissions. It returns no record IDs, payloads, tokens or financial amounts.
- Both diagnostic queries executed successfully against hosted database. All four queues have zero jobs; outgoing/credit unconfirmed counts and inbound attention count are zero; cron not installed; outgoing, credit and inbound release flags false.
- This is an idle locked-state baseline only. No scheduler activation, live workload, alert delivery, throughput or recovery-time claims. Before release, establish authorized operator monitoring, test missed runs and outages under controlled load, and set agreed thresholds and escalation contacts. No hosted mutation or provider request was performed.

## 17.2f — permanent read authorization and payment mutation candidate (2026-12-15)

- Signed-JWT candidate CI commit 4f3373bdf8fe621666bd16c9205c7f46c8ce8140: full ERP validation and local database validation both passed, including actual authenticated HTTP, cross-company denial, actor injection, disabled membership, revoked sessions, tampered JWT and cleanup checks.
- Hosted migration 20261215061229_m17_session_bound_fiscal_register applied successfully and mirrored in GitHub commit 62c358609664bc9fe90fc3cbcc93a78e1527962b. Version obtained from the hosted migration history; local Supabase CLI not available in this execution environment. Public invoker plus narrowly scoped private definer only expose four read-only register projections using current auth.uid() and session/company membership. No new fiscal table privileges or write RPC grants. Existing service-only read endpoints retained for compatibility pending Edge Function cutover.
- Updated CI to test the migrated register instead of reinstalling/dropping it (b7bf9a1caf2e16fc397dbaa0957cfdf99601806b). Hosted updated ACL audit passed; authenticated role without session claims denied; advisor remains 31 INFO plus leaked-password-protection WARN, no new reported warnings.
- Commit 2e324c9ea979c5a5ccdb69a136a3afb53830e9d6 routes outgoing, incoming, credit and payables register reads through original user JWT instead of the privileged actor-parameter RPCs. Edge Function source only, not deployed in this pass. Full migrated-stack and updated application CI pending.
- Commit 7f9934f51c8b5e1cace4771b1abdd5db24134528 adds typed payment and reversal transaction-bound authorization candidates inside the disposable accounting fixture. These derive actor from the current session and require explicit confirmation, retain existing accounting release gates and underlying duplicate/overpayment protections, and test cross-company denial, disabled membership, recorded actor, replay, and final payable balance. Not migrated or deployed. Test execution pending. New hosted audit (659dcdc91599fe7e0d56a0430d4f6c8b0d681f77) passed and asserts these candidate functions are absent outside the fixture.
- Other mutations, purpose-specific DB/worker roles and independent reviewer onboarding still need implementation and testing. Do not enable live switches or grant direct writes.

## 17.4a — synthetic selected-data restoration rehearsal

- Commit 3b653f2ca6ef1a2598fa66e04c8f55aed70d06d1 adds scripts/m17_synthetic_restore_drill.sh, integrated into CI by 5b14910c83b1474ff0e00eaa5870a06a8e435461. It exports selected synthetic invoice, quotation, expense and draft rows from the disposable local container, restores into a separate uniquely named scratch database, compares canonical whole-row exports byte-for-byte and checks invoice net/VAT/total arithmetic. Temporary local files use restricted permissions and are cleaned up; archive contents are not printed or published. The job reports elapsed seconds only on success.
- This is a selected-data rehearsal, not full database/schema/auth/storage/secret recovery, nor a hosted backup. CI result pending; no recovery time objective or actual production restoration has been established. Full isolated restoration with approved backup plan and evidence remains open.
- Hosted release gates remain false. No live ASP requests, scheduler activation, hosted financial data changes or production transmission.

## 17.2g / 17.3 — verified read-path deployment and release decision (2026-12-15)

- Commit 2e324c9ea979c5a5ccdb69a136a3afb53830e9d6 passed both full ERP and local database CI, including the migrated session-bound register tests. Deployed its exact ten live-connect source files to hosted wafeq-live-connect version 14 (ACTIVE). Read-back comparison matched 10/10 files. Retained existing custom request authentication and gateway configuration to support OAuth callback and worker requests. All seven SQL release switches checked false after deployment; no live provider requests made. No hosted authenticated customer smoke test was performed.
- New payment candidate/restore CI on 5b14910c83b1474ff0e00eaa5870a06a8e435461 failed due to malformed dollar-quote delimiters in the SQL fixture before the selected-data restore step ran. Corrected in commit 134ff1b829013fbcf5615bb03e12626d068db3ce. Corrected CI pending; no payment authorization migration or restore success is claimed.
- Official Ministry of Finance ASP register checked on 2026-12-15: Wafeq FZ-LLC is listed, registration number 129932. Source: https://mof.gov.ae/en/about-us/initiatives/einvoicing/einvoicing-accredited-service-providers-asps/ . Accreditation framework: https://mof.gov.ae/en/news/ministry-of-finance-issues-decision-on-accreditation-of-einvoicing-service-providers-under-updated-regulatory-framework/ . Actual ERP integration agreement, taxpayer authorization, applicable company tax scope and production provider acceptance are not proven by the listing. Provider go-live documentation could not be opened in this verification.
- Release decision: NO-GO. Remaining engineering: validate payment fixture and restore rehearsal; transaction-bound authorization for other financial mutations; purpose-limited worker credentials; independent reviewer workflow; monitored scheduler and outage rehearsal. Remaining owner/third-party decisions: confirm approved hosting/retention and backup plan, nominate independent tax/accounting reviewer, confirm each company's ASP agreement/consent and scope, approve controlled pilot and actual provider acceptance. No fabricated approvals, no automatic paid or live transmissions. M17 remains open; no whole-ERP SaaS security readiness claim.
