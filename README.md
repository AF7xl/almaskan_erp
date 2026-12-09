# Al Maskan ERP

Private internal Flutter workspace for Al Maskan. Milestone 1: project-centered UI design preview, NOT a production system. All data is fictional; editable demo operations are temporary and reset on restart. Do not enter real company data.

## Run locally (Windows or Chrome)
Install Flutter 3.35 or newer (Dart 3.7.2 minimum project constraint). From the repository root:
```powershell
flutter pub get
flutter analyze
flutter test
flutter run -d chrome
```
Use `flutter run -d windows` on a Windows machine with the Flutter desktop toolchain. If a platform runner is absent, generate it with `flutter create --platforms=windows,web --project-name almaskan_erp .` (do not use --overwrite).

## Scope
Dashboard, searchable projects, project detail and document tabs, customer history, finance, searchable documents, reports and settings. Mock data and temporary demo edits; financial values are integer fils. Draft creation controls explain that production storage is not yet connected. No authentication, persistence, PDF issuance, live financial data or tax compliance claims yet.

## Relationship to LedgerPro
The existing Flutter architecture and platform scaffolding inform this version. LedgerPro's legacy local storage and invoice workflows are intentionally not active; its PDF and print logic can be adapted once the new document model is ready. Original repository remains unchanged.

## Acceptance
Run analyzer and tests, then manually check narrow and wide layouts, project tabs, document searching and customer history before beginning the separate Supabase milestone.

## 0.2 design revision
Dark red theme, responsive project and customer grids, provisional billed-revenue/cost result, pending variations, LPO tracking, company finance, in-memory admin/material expense entry and date-filtered XLSX, sample statement PDF, attendance and tomorrow assignment previews. All edits disappear on restart; no employee authentication or shared records yet. Do not use exports for actual VAT submissions. Labour attendance is allocated separately from purchases. Cost excludes VAT marked recoverable; eligibility must be reviewed. Production financial rules, dates, receipt allocations and access control still require verification.

Drivers mark attendance for workers assigned to them by the supervisor. The supervisor chooses project and attendance driver for today or tomorrow. Employees have a read-only preview of their sites, driver and attendance status. Daily attendance is unique per worker and date; repeated marks replace the previous status, and a marked roster is locked. Production role enforcement, persistence and correction audit trail are not implemented yet.

## Typography
Lato is bundled locally from Google Fonts (https://github.com/google/fonts/tree/main/ofl/lato), licensed under SIL OFL 1.1; see assets/fonts/OFL.txt. No runtime font download. This changes application typography, not document PDF fonts.

## Milestone 2 — authentication foundation
Default run is the live login gate. Demo UI remains available with `flutter run -d chrome --dart-define=ERP_DEMO=true` and contains fictional records only. Live login reads an active membership from `erp_members`; users without membership cannot access company data. Business modules are not yet connected. No self-registration or role changes in the app. First administrator must be provisioned through the Supabase dashboard and a trusted database operation. The public project key is client-safe; never commit service keys. Dependency lockfile and local Flutter verification are pending.

Live authentication now loads the company record and routes active members to an explicit role-specific workspace. Unconnected modules are clearly labelled and never show demo financial data. UI navigation is not an authorization boundary; future tables must have their own RLS policies. First admin login reported successful. Other role logins and Flutter verification remain pending.

## Milestone 3
Admin-only live ERP; both companies are independently authorized via erp_company_access. Company profile and numbering settings are live. Numbering is per company, year and kind; invoices and tax invoices share invoice kind, variations use quotation kind. The private allocator must be called inside the future issuance transaction; clients cannot reserve numbers. No workforce or attendance workflows remain in UI or demo operations. Company salaries are overhead, project margin uses material expenses only. Logo/stamp/signature upload and actual document issuance are pending. Do not enter financial records until the relevant milestones pass. Switch company before editing settings; save explicitly before switching. Local Flutter tests pending.

### Project-centered navigation
Sidebar: Dashboard, Projects, Customers, Finance, Expenses, Reports, Settings. Quotations, variations, normal invoices and tax invoices are managed inside the relevant project. No standalone supplier directory; supplier names remain part of material expense entries. Milestone 4 covers customers and projects only. Live document creation is pending its respective milestones.

## Milestone 4 — customer and project records
Live company-scoped customers, multiple contacts, project creation, optional LPO, project status and project-specific document tabs. The backend generates immutable project numbers inside the insert transaction. Existing project customer and company cannot be changed. No delete operation. Drawings/private assets are pending separate storage integration. No financial records or documents are created in this milestone. Local Flutter verification pending.

### Private files
Project drawings and supporting documents use the private erp-project-files bucket, PDF/PNG/JPEG up to 6 MiB. Company logo, stamp and signature use erp-company-assets, PNG up to 2 MiB. Client file header checks are preliminary, not malware scanning. Project attachments are append-only; company assets can be replaced with confirmation. Future issued documents must snapshot their PDF and company details. Storage HTTP and Flutter runtime tests, including file-picker lockfile resolution, are pending final acceptance. No public URLs.

## Milestone 5 — quotation engine
Project-scoped quotation and variation drafts, revisions, exact server-side numeric rounding, discounts apportioned to lines, 5% VAT, immutable issued content and snapshot of company/customer/project, issue-time independent numbering. Revisions use the base QT number with -R suffix; variations use independent QT numbers in the same sequence. The effective accepted quotation is the highest approved revision per family; older versions retain historical approval. PDF export uses saved snapshots and amount in words. Logo/stamp/signature embedding and archival PDF byte persistence remain pending; generated PDFs are not yet production approved. Invoice conversion and revision-after-billing protections are deferred to M6. Local Flutter tests pending final acceptance.

## Milestone 6 — invoice engine
Both invoice kinds use the same company/year numbering sequence and one common billing ledger against approved quotation families. Full remaining, incremental installment percentage, and per-item cumulative work or informational percentage with explicit charge. Saved drafts are recalculated on edit; issuance locks the project and rejects stale calculations or overbilling. Issued content is immutable. Tax invoice issuance requires configured company TRN and supply date. VAT rounding is cumulative across the quotation family to reconcile to the approved quotation; tax treatment, independent invoice rounding and tax compliance still require specialist review before real issuance. Revision of already billed quotations is blocked pending controlled contract amendments/credit notes; use separate variations for additional scope. PDF layout implemented without logo/stamp/signature embedding or immutable archived bytes. Flutter runtime and PDF tests pending final acceptance. Do not issue real documents yet.

## Milestone 7 — receipts and statements
Posted receipt vouchers, initial manual allocations and later credit allocation batches are append-only. Customer-wide locks protect receipt/invoice balances; bank/cheque references are required and unique per company/method. Finance overview, project payment tabs and customer statements are connected. Customer statements recognize the full receipt once; project statements recognize only allocated amounts, effective no earlier than invoice issue. Date-filtered statements include opening and closing balance. Receipt voucher PDF snapshots initial allocations, while later allocations remain visible in history. Receipt reversal/correction controls, PDF visual validation, immutable PDF archives and end-to-end runtime verification remain pending. Do not enter live financial transactions yet.

## Milestone 8 — expenses
Company-specific administrative register (date, expense, where, net, VAT, gross) and material register (date, invoice reference, supplier, project/remarks, net, VAT, gross). No supplier module. Material invoices appear once in company totals and are split into project allocations with exact VAT reconciliation; remaining stock/unassigned purchases remain unallocated. Actual VAT is entered, with optional 5% helper and explicit evidence-based VAT marked recoverable, default zero. Corrections require reason, optimistic version check and immutable audit history; no delete. Date-filtered XLSX has separate admin/material sheets and a project allocation reconciliation sheet; allocation sheet is a breakdown, not extra purchases. Project export includes only that project's allocation. Expense receipt attachment, runtime testing, historical import and VAT compliance review are pending. Do not treat exported totals as a VAT return.

## Milestone 9 — reporting
Single security-invoker SQL snapshot `erp_financial_report` returns current lifetime balances separately from selected date-range movements. Latest approved revision per family only, approved variations included, drafts excluded. Receipts are counted once; allocations and unallocated credit are separate. Material costs include VAT not marked recoverable; unallocated purchases are identified separately. Billed net less recorded costs is not statutory profit, and receipts less expenses is not represented as cash flow. VAT summary uses invoice issue/expense dates, separates normal and tax invoice VAT and is not a VAT return. Dashboard, project overview, report tabs and XLSX export connected. Report period limited to 731 days. Flutter runtime, XLSX rendering and acceptance remain pending.

## Milestone 10 — release readiness
Engineering acceptance gates are recorded in docs/RELEASE_GATES.md. CI uses a pinned baseline Flutter SDK for analyzer/tests/web build; results and generated dependency lockfile must be verified. Demo is opt-in. Token refresh no longer tears down active forms while an authorized member is present. No production deployment or live financial imports authorized by this milestone alone.

Expense attachments are private, append-only PDF/PNG/JPEG files up to 6 MiB, scoped to the original expense ID. Shared allocations reference the same supporting documents. Storage HTTP tests and malware scanning remain pending.

M10 supersedes M6 cumulative VAT rounding: VAT is now rounded to the nearest fils per billed line and summed on each invoice. Net contract caps are unchanged; aggregate invoiced VAT can differ slightly from the quotation estimate due to independent line rounding. Tax invoice issue also requires company address. The normal-invoice workflow still needs tax-treatment review before production. No existing invoice data at migration time.

M10: company document assets are append-only versions. At issue, quotation/invoice/receipt snapshots capture current asset object paths. PDFs use those versions. First successful export is saved in the private append-only `erp-issued-pdfs` bucket; later exports return the same bytes. This is client-generated archival, not server-generated/attested issuance; a document not yet exported has no PDF archive. Runtime Storage tests and visual review remain required.

M10 controlled corrections: release an allocation back to customer credit without changing the original receipt; reverse a genuinely erroneous/failed receipt with signed allocation and receipt movements; fully credit an issued invoice only after active allocations are released. Original records remain immutable. Full credit restores net billable value. Reports use signed movements and dated correction events. Partial credit notes, refunds and tax-treatment approval remain out of scope for this correction workflow and require further review before applicable real use. Correction PDFs are archived on first export.

### Safe acceptance testing
Use local Supabase via `docs/ACCEPTANCE_TEST.md`. The `ERP_TEST` flag requires a local API and displays a test banner. Do not enter synthetic financial transactions in the hosted database. Recovery prerequisites: `docs/RECOVERY_RUNBOOK.md`.
