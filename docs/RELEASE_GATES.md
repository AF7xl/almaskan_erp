# ERP release gates — M10

Status: engineering verification in progress. Not approved for live financial use.

## Build gate
- Resolve dependencies against a supported Flutter SDK, commit generated pubspec.lock.
- Run analyzer, all unit/widget tests and release web build; fix failures.
- Validate Windows build if that platform is used.
- No live database credentials or data in CI; tests must use synthetic data or mocks.

## Financial gate
- Confirm tax invoice issue with verified company details and supply dates.
- Review UAE tax point, invoice requirements, rounding, normal invoice treatment and e-invoicing applicability with qualified adviser.
- Implement controlled invoice/receipt reversals and credit notes; reconcile every downstream report.
- Validate concurrent issuance and allocation, retry behaviour, duplicate protection, audit history.
- Confirm starting numbers against existing issued company documents before production.

## Documents
- Compare actual quotation, invoice, receipt and statement PDFs with supplied company examples.
- Snapshot approved logo/stamp/signature versions; archive issued PDF bytes and verify integrity.
- Test private attachments (project, company, expense); MIME validation is not malware scanning.
- Verify actual XLSX exports, dates, totals, filters, and split allocations.

## Security and operations
- Verify sign-in, logout, session expiry, revoked membership, company switching and direct REST/storage denial.
- Disable public signup if enabled; resolve leaked-password protection advisory or document compensating controls.
- Verify hosting and HTTPS, dependency lockfile and supply-chain review.
- Confirm database backup and private object backup separately; perform isolated restore drill.
- Do not deploy or import existing financial records until these gates and user acceptance pass.

## Acceptance
- Use synthetic data in isolated test environment, not real business records.
- Two companies, multiple customers/projects, revisions, both invoice types, cumulative/informational percentages, partial receipts and credit, shared material purchases, date-filtered reports.
- Verify balances against independently calculated expected values and retain evidence.
- User performs systematic acceptance only after engineering fixes are ready.

## Tax review finding (2026-12-09)
FTA public clarification VATP006 requires net and tax per full-tax-invoice line and mathematical rounding per line: https://tax.gov.ae/DataFolder/Files/Pdf/06-Tax-Invoices.pdf . M10 replaces cumulative VAT rounding with per-invoice line rounding, retaining the approved net contract cap. PDF invoices are not structured UAE eInvoices: https://mof.gov.ae/en/about-us/initiatives/einvoicing/ . Normal payment claims must not substitute for required tax invoices; obtain qualified review of the chosen workflow and each entity's eInvoicing applicability before release.

Full receipt reversal, allocation release, and full invoice credit after allocation release now have append-only ledger controls and signed report reconciliation. Partial credit notes and refunds are not implemented; do not use a reversal to simulate a refund. Review tax credit note requirements with qualified adviser. Full correction controls require runtime acceptance and PDF visual checks.

CI baseline fixed and resolved pubspec.lock committed; strict analyzer, tests, and web release builds passed on the dependency-lock revision. Latest document/correction revision must independently pass. Asset version paths are captured at issuance, first exported PDF bytes archived privately; server-origin attestation and HTTP storage tests remain outstanding. Signed credit/reversal movements are included in reports and statements, and correction PDF generation tests added.

Latest completed Flutter validation for commit 0f76141226c8e204d900e23289b9c24b2c21ceed passed (run 48322537441). Added isolated local acceptance instructions, REST/storage concurrency smoke workflow, and recovery runbook. New workflows must pass independently. Hosted backup restore, hosted Auth settings, visual acceptance, company settings, and tax review remain release blockers.

## Acceptance baseline (verified 2026-12-09)
Commit `7632f548402c1afd6fd91aca0a1bd7c98a2e39d7`: both workflows passed — Flutter validation run [48324959367](https://github.com/AF7xl/almaskan_erp/actions/runs/48324959367) and local database validation run [48324959118](https://github.com/AF7xl/almaskan_erp/actions/runs/48324959118). Seventeen hosted and repository migration versions match. The local stack verified real authenticated REST, competing full invoice issuance and receipt allocation, and company/project private file access. The expanded final smoke suite must pass independently; no live financial test records were created. Engineering handover is separate from production approval. The outstanding external gates are business acceptance, actual legal details and numbering, hosted authentication settings, hosted backup/restore, tax review, and applicable partial credits/refunds.

## M11 design handover
The M11 UI redesign uses the existing business rules and schema. The final UI acceptance checklist is in UI_ACCEPTANCE.md. Require a green latest Flutter CI run plus manual local acceptance; do not infer hosted readiness from widget tests or the web build. Existing financial, operational and tax gates above remain in force.
