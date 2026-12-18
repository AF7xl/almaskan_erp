# E-invoicing: Wafeq Sandbox and Live

## Customer workflow

InfitBooks uses platform-owned provider credentials and individual company grants. Customers do not paste developer API secrets into Flutter. Sandbox and Live have independent keys, OAuth clients, taxpayers, grants, documents and callbacks; switching screens never promotes a test document.

Deploy the updated sandbox function before the Flutter client. The client requires the server’s current validation flag before showing the send action. The server checks expiry again at submission.

1. Open E-invoicing, choose Sandbox, then Connection.
2. Connect Wafeq. New customers grant read and write access in one Sandbox OAuth approval; existing read-only grants can be upgraded. Return and select **Go to invoices**. Use **Refresh connection** if approval is still pending.
3. Open Sandbox → Practice. Use Try a sample invoice to create a fictional AED 1,000 net / AED 50 VAT test invoice without creating any accounting invoice, or choose Use my invoice and prepare a test copy from a supported issued tax invoice. Only one fictional starter per practice route and authorization is created; later requests reopen the saved test.
4. The server reconciles the saved standard-rated percentage tax invoice, copies its amount and issue date into a new sandbox document, generates its own test reference, and substitutes fictional buyer/details. The ERP source, customer identity, project description, and original invoice number are not transmitted. The original accounting record is never updated.
5. Choose normal delivery, the official Sandbox buyer-not-on-Peppol route, or unavailable-directory practice. Select **Check invoice** for provider validation. Only the expected document type, ordinary profile, exact route and recipient, zero errors and zero warnings qualify. The unavailable-directory exercise must not submit. Successful validation is tied to the exact version and expires after 15 minutes; older saved validations must be refreshed. Review the amount and explicitly confirm **Send test invoice**.
6. Submission is atomically reserved before network I/O. Status checks verify provider document/source identity, currency, total, delivery and the sandbox tax observation separately. If submission is uncertain, **Find original submission** looks up the original idempotency key without issuing another submission.
7. Review Sandbox → Status. A queued receipt means Wafeq accepted the test submission. Choose Check status on that same record. After a submission or a pending check, the open screen can repeat the lookup up to three times at ten-second intervals. A missing or incomplete invoice can trigger one outbound lookup of the latest 50 records. Ambiguous or contradictory identities block verification. No check resubmits a document.
   - Wafeq simulates tax reporting. A simulated report is never evidence of a live FTA filing.
   - Sent and received by the access point are intermediate delivery steps. Forwarded and confirmed are final delivery outcomes. Neither establishes buyer approval.
   - Apply the sandbox tracking migration before updating the Edge Function. Only fixed reason codes and simulated report outcomes are saved. Previously unavailable checks require a fresh lookup.
   - [Wafeq UAE tracking guide](https://docs.wafeq.com/uae-einvoicing/track-a-document) Advanced test fixtures remain available separately.
8. For a normal-route invoice, use **Check invoice details** after a successful provider status check. The existing independent one-line UBL verifier compares seller/buyer IDs, invoice number, issue date, currency, line price/quantity/unit, 5% VAT, net/VAT/gross/payable totals, references and absence of extra adjustments. Unavailable or discrepant XML is never a pass. A changed XML fingerprint invalidates the earlier match.
9. A verified and delivered Sandbox invoice can be used for one full cancellation credit note (381). This uses an independent reference and idempotency key, positive original amounts, the same fictional buyer and exact original provider document ID. It checks for an existing provider credit before preparing/validating/sending and never alters the accounting invoice. Credit-note XML reconciliation and partial credits remain unavailable.
10. Live uses its existing independent authorization, invoice preparation, draft register, submission, incoming invoice and credit note workflows. Sandbox copies cannot be transmitted to Live.

Current customer-copy scope: issued, uncredited, nonremoved, standard-rated percentage tax invoices with exact local financial reconciliation. The test payload presents the same billed amount as a single service charge, not a new contract measurement. The generated sandbox document does not certify real buyer identity, external credit history, or legal/tax classification. It does not build an externally linked prior-invoice chain. Existing synthetic contract and XML tests remain separate. General invoice types, special VAT cases, real-scope and history review, incoming documents, partial credits, credit-note and report-only XML checks, rejected-document corrections, webhook acceptance and additional ASP adapters require separate implementation/acceptance. A matching ordinary test XML does not certify the entire UAE e-invoicing lifecycle.

## Replacing the provider

Wafeq is the only installed provider. A provider change is a controlled release. Never redirect an uncertain or previously submitted invoice to a different provider.

1. Implement the new service behind the same application actions. In `lib/einvoice_provider.dart`, configure the display name, provider ID, independent sandbox and live functions and exact HTTPS approval paths. Keep secrets on the server. A customer cannot supply an endpoint or pick a provider per request.
2. Use `createCustomerSandboxWorkflow` in a separate function with the new adapter, company access checks and a dedicated grant store. See `wafeq_sandbox_provider.mjs` for the contract. Implement the scenario and copy builders, reference and grant checks, and the grant-bound validation, submission, original receipt lookup, tracking, credit eligibility and document verification calls. Normalize only verified evidence. Use a separate `erp_<provider_id>_sandbox_documents` table with equivalent access controls, uniqueness and revision checks.
3. Implement and test the new provider's onboarding, callbacks, incoming documents, live checks, live submission, worker and authenticated webhook handling separately. The existing Wafeq functions and operator diagnostics are specific to Wafeq. Changing Flutter configuration alone cannot switch these services.
4. Run the alternate-adapter and Flutter tests, then test with the new provider's sandbox. Include revoked access, wrong company, incorrect amount, duplicate taps, late responses, missing reports, credit notes and recovery after a timeout.
5. Before cutover, pause new sends and reconcile outstanding submissions with the original provider. Preserve original references, audit records and access for late responses. Confirm each company's provider appointment and obtain fresh authorization. Keep live disabled until the new setup is verified. On rollback, pause and reconcile again before restoring the previous routing. Never copy grants or replay submissions across providers.

## Administrator: real sandbox connection

- Register the Sandbox OAuth callback in Wafeq Developer settings.
- Hosted: register https://<approved-test-project>.supabase.co/functions/v1/wafeq-sandbox-connect.
- Local developer preview: register exactly http://localhost:54321/functions/v1/wafeq-sandbox-connect and set WAFEQ_SANDBOX_CALLBACK_URL to that value. Wafeq documents support for localhost callbacks in Sandbox. This exception is sandbox local only.
- Server secrets only: WAFEQ_SANDBOX_CLIENT_ID, WAFEQ_SANDBOX_CLIENT_SECRET, WAFEQ_SANDBOX_API_KEY (a pk_test_ key). For local testing save these values and WAFEQ_SANDBOX_CALLBACK_URL in the git-ignored `supabase/functions/.env` file. Use a separate test key for local development. Never put credentials in Dart, Git, chat or logs.
- Use separate test taxpayers. The customer clicks Connect; the platform operator configures the provider once.
- Apply the new migration using the reviewed local/staging migration workflow, then run the updated Edge Functions. Do not deploy to production before acceptance. For local preview, stop the local stack using `npx --yes supabase@2.118.0 stop` (no --no-backup), then run `./scripts/start_preview.ps1 -View erp` so the stack reads the env file. Do not reset or delete existing data.
- The local preview launcher now applies pending migrations only after verifying the loopback API URL. If the sandbox status request fails, check the local Edge Runtime logs for `WAFEQ_SANDBOX_FAILURE`; the diagnostic contains only an internal stage, category, HTTP status and recognized error code, not tokens, company data, or raw error messages.
- If an XML download is unavailable, inspect `WAFEQ_SANDBOX_XML_UNAVAILABLE` in local Edge Runtime logs. Independently verify any signed-download hostname with Wafeq before allowing it through WAFEQ_SANDBOX_XML_DOWNLOAD_HOST; never log or share the signed URL.
- Confirm the actual validation, submission, receipt recovery and status from Wafeq sandbox. The unit tests use mock API responses; they do not certify a real ASP transmission.

## Live and commercial release

The provider organization needs its distinct Live OAuth client, API key, HTTPS callback, active subscription/available seats and per-business authorization. Confirm the negotiated partner agreement with Wafeq before commercial release. Keep live send/credit/accounting release gates locked until individual readiness and provider acceptance have been approved. The live application, live provider keys and production database were not deployed or changed by this sandbox feature. Do not share developer keys with customers.

## References

- https://wafeq-e-invoicing-asp.readme.io/docs/sandbox
- https://wafeq-e-invoicing-asp.readme.io/docs/authentication
- https://wafeq-e-invoicing-asp.readme.io/docs/connect-a-taxpayer
- https://wafeq-e-invoicing-asp.readme.io/docs/go-live
