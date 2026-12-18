# E-invoicing: Wafeq Sandbox and Live

## Customer workflow

InfitBooks uses platform-owned provider credentials and individual company grants. Customers do not paste developer API secrets into Flutter. Sandbox and Live have independent keys, OAuth clients, taxpayers, grants, documents and callbacks; switching screens never promotes a test document.

1. Open E-invoicing, choose Sandbox, then ASP Connection.
2. Connect Wafeq. New customers grant read and write access in one Sandbox OAuth approval; existing read-only grants can be upgraded. Return and refresh. Test API access if needed.
3. Create/issue a supported tax invoice in the accounting workspace, then open Sandbox → Outgoing Invoices and Load issued invoices. Select the invoice to prepare a test copy.
4. The server reconciles the saved standard-rated percentage tax invoice, copies its amount and issue date into a new sandbox document, generates its own test reference, and substitutes fictional buyer/details. The ERP source, customer identity, project description, and original invoice number are not transmitted. The original accounting record is never updated.
5. Validate with Wafeq's actual validation endpoint. A successful response is saved and tied to the exact draft. Validation expires after 15 minutes. Review the amount and explicitly confirm Send sandbox e-invoice.
6. Submission is atomically reserved before network I/O. Status checks read the document and reconcile the provider total. If submission is uncertain, Recover receipt reads the original idempotency key, not a second POST.
7. Review Sandbox → Submission Status. Real FTA reporting and delivery do not occur in sandbox. Advanced test fixtures remain available separately.
8. Live uses its existing independent authorization, invoice preparation, draft register, submission, incoming invoice and credit note workflows. Sandbox copies cannot be transmitted to Live.

Current customer-copy scope: issued, uncredited, nonremoved, standard-rated percentage tax invoices with exact local financial reconciliation. The test payload presents the same billed amount as a single service charge, not a new contract measurement. The generated sandbox document does not certify real buyer identity, external credit history, or legal/tax classification. It does not build an externally linked prior-invoice chain. Existing synthetic contract and XML tests remain separate. Unsupported tax categories, general invoice types, sandbox incoming/credit-note customer workflows and additional ASP adapters require separate implementation/acceptance.

## Administrator: real sandbox connection

- Register the Sandbox OAuth callback in Wafeq Developer settings.
- Hosted: register https://<approved-test-project>.supabase.co/functions/v1/wafeq-sandbox-connect.
- Local developer preview: register exactly http://localhost:54321/functions/v1/wafeq-sandbox-connect and set WAFEQ_SANDBOX_CALLBACK_URL to that value. This exception is sandbox local only.
- Server secrets only: WAFEQ_SANDBOX_CLIENT_ID, WAFEQ_SANDBOX_CLIENT_SECRET, WAFEQ_SANDBOX_API_KEY (a pk_test_ key). Never put credentials in Dart, Git, chat or logs.
- Use separate test taxpayers. The customer clicks Connect; the platform operator configures the provider once.
- Apply the new migration using the reviewed local/staging migration workflow, then run the updated Edge Functions. Do not deploy to production before acceptance. For the local preview, restart the local stack/runtime after setting test-only credentials; do not reset or delete existing data.
- The local preview launcher now applies pending migrations only after verifying the loopback API URL. If the sandbox status request fails, check the local Edge Runtime logs for `WAFEQ_SANDBOX_FAILURE`; the diagnostic contains only an internal stage, category, HTTP status and recognized error code, not tokens, company data, or raw error messages.
- Confirm the actual validation, submission, receipt recovery and status from Wafeq sandbox. The unit tests use mock API responses; they do not certify a real ASP transmission.

## Live and commercial release

The provider organization needs its distinct Live OAuth client, API key, HTTPS callback, active subscription/available seats and per-business authorization. Confirm the negotiated partner agreement with Wafeq before commercial release. Keep live send/credit/accounting release gates locked until individual readiness and provider acceptance have been approved. The live application, live provider keys and production database were not deployed or changed by this sandbox feature. Do not share developer keys with customers.

## References

- https://wafeq-e-invoicing-asp.readme.io/docs/sandbox
- https://wafeq-e-invoicing-asp.readme.io/docs/authentication
- https://wafeq-e-invoicing-asp.readme.io/docs/connect-a-taxpayer
- https://wafeq-e-invoicing-asp.readme.io/docs/go-live
