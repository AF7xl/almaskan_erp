# M11 — final UI acceptance checklist

Use the isolated local test database in ACCEPTANCE_TEST.md, never the hosted company database for synthetic records. ERP_DEMO is the old illustrative workspace and is not the redesigned live UI.

## Visual and interaction checks

- Login: invalid input, password visibility, successful sign-in, sign-out; at 1440×900, 1366×768, 1024×768 and 390×844.
- Dashboard: exactly five main metrics, date presets, custom date selection, refresh, variation LPO list, recent activity. Lifetime balances must not change when selecting another period.
- Projects and customers: search, filters, table/card views, open project from customer, all document tabs, customer contacts, create/edit records.
- Quotation and variation: add/search saved services, override rates, add/duplicate/remove items, fixed/percentage discount, draft review, cancel/discard, issue, revise and PDF. Use a long description and at least 15 lines. Check all fields are readable, scrolling and focus work, totals remain reachable.
- Invoice and tax invoice: full remaining, installments, cumulative work percentages, display-only percentages and manual amount. Confirm previous billed value and no overbilling.
- Finance: customer filter, search, invoice status, receipt credit filter, partial allocation, fill available, confirmation, receipt voucher, release allocation, reversal, statement date range and PDF.
- Expenses: both required registers, dates, unallocated filter, actual VAT, project split, correction reason/history, attachments and Excel. Verify a supplier invoice is counted once.
- Reports: summary, searchable project/customer tables, expenses/VAT, period presets and full Excel. Check dates and amounts.
- Settings: four sections; profile, bank details, terms, numbering years, saved service rates, upload/replace/download logo/stamp/signature. Switch companies and verify no data from the other company is displayed.
- Responsive behavior: collapse/expand sidebar, mobile drawer, scroll long tables horizontally, resize editors, confirm action buttons remain reachable. Check keyboard Tab and Enter interactions and long company/customer/project names.
- Test retries after a network interruption with synthetic records only, and verify no duplicate financial documents.

Record PASS / FAIL, viewport, expected versus actual, screenshots and the document reference. Compare totals and exported PDFs against ACCEPTANCE_TEST.md. A green CI run is engineering validation, not visual or production approval. Actual browser rendering, Windows build if needed, hosted backup restore, authentication configuration and tax review remain separate release gates.
