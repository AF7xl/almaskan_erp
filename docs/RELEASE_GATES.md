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
