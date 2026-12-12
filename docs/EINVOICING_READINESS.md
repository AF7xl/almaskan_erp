# UAE e-invoicing — milestone 1 (read-only)
2026-12-12. Target provider: Wafeq sandbox. No production connector or credentials in this milestone.

## Existing ERP mapping audit
- Immutable issued invoice ID/number, issue timestamp, supply date, seller and buyer snapshots, invoice kind, subject, saved charge/VAT totals in integer fils, original quote/project links.
- Seller and buyer addresses are unstructured; TRN is optional on customer. Need structured address components, country, electronic endpoint identifiers and verified tax identity/registration treatment. Do not infer TIN or fabricate values.
- Current company access is restricted to two companies; maintain existing RLS and avoid service-role access from the client.
- Normal invoices and tax invoices both affect receivables. Determine which represent an actual reportable supply versus a claim or duplicate before mapping. Tax-percent and work-progress lines retain contract quantities/rates; **never map those blindly as billed quantities/rates**. Reconcile billed amounts, taxable basis and VAT against saved fils. Determine treatment of advances, preceding invoices and retention with accountant.
- Credit notes are append-only, original invoice must be referenced. Incoming supplier invoices need separate payables/review, not automatic paid expenses.
- Saved invoice snapshots are immutable; do not silently supplement missing historical legal fields or resubmit historical invoices.

## Next safe milestone
Use a separate sandbox/test taxpayer, OAuth developer app, fixed provider endpoints, server-side secret storage, company-scoped authorization and single-use state. Verify identity/scopes, expiry, callback handling and disconnect. No live credentials in Flutter, repo, chat or logs. Do not send real business data to sandbox.
Then map synthetic invoice to provider schema, validate, submit with stable idempotency key and reconcile async status; never infer successful delivery from HTTP success. Incoming invoices and credit notes after outgoing verification.

## References
- https://mof.gov.ae/en/about-us/initiatives/einvoicing/
- https://wafeq-e-invoicing-asp.readme.io/docs/sandbox
- https://wafeq-e-invoicing-asp.readme.io/docs/connect-a-taxpayer
- https://wafeq-e-invoicing-asp.readme.io/reference/send_invoice_api_v1_invoices_post

The preflight screen is not a compliance certificate, provider validation, complete mandatory-field audit or submission register. Latest 100 issued invoices per company; no external calls or database writes.
