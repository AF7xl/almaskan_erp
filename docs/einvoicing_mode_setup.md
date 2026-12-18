# E-invoicing: practice, provider sandbox, and live activation

## Customer experience

E-Invoicing opens in **Sandbox → Practice**. The training invoice uses only fictional information and integer fils. A customer can choose a standard or percentage-billing example, create a training draft, validate it, simulate submission and inspect a simulated outcome. It also supports intentionally missing information and simulated rejection. This is a local teaching exercise, not PINT-AE certification, Wafeq validation, a fiscal invoice, customer delivery or FTA reporting. Practice is repeatable and is never stored in an ERP financial register.

**Sandbox → ASP Connection / Provider Tests** is the optional real Wafeq ASP sandbox. It uses the existing separate fictional taxpayer grant, test-only key, validation, submission, reconciliation, recovery and webhook flows. No actual ERP customer invoices are selectable in this environment.

**Live** is the separate real company workspace: Live setup, Outgoing Invoices, Draft Register, Submission Status, Incoming Invoices and Credit Notes. Local real-invoice preparation does not send anything. The setup screen reports release evidence but can never authorize an invoice.

## Administrator: actual Wafeq Sandbox connection

1. Sign into the Wafeq ASP portal and select **Sandbox**. Complete organization setup (API key, OAuth client, callback, optionally test webhook). This does not activate Live.
2. For a hosted test environment, register `https://<test-project>.supabase.co/functions/v1/wafeq-sandbox-connect` as the Sandbox OAuth callback. Use a dedicated non-production project/company for the integration acceptance tests.
3. Store the sandbox credentials **only in server-side Edge Function secrets**:
   - `WAFEQ_SANDBOX_CLIENT_ID`
   - `WAFEQ_SANDBOX_CLIENT_SECRET`
   - `WAFEQ_SANDBOX_API_KEY` (must be a test key beginning with `pk_test_`)
4. Optional developer-only localhost test: register the exact `http://localhost:54321/functions/v1/wafeq-sandbox-connect` redirect URI in the **Sandbox** OAuth client, and set server-side `WAFEQ_SANDBOX_CALLBACK_URL` to that same exact URL. The callback resolver accepts it only for the dedicated local Supabase gateway. The Wafeq portal permits localhost for Sandbox; this exception never applies to Live. Do not use a production/live key in local development. The default local preview needs no provider credentials and does not automatically configure this integration.
5. Restart the local Edge Function runtime with the locally stored test-only environment, or deploy the reviewed functions to the intended hosted test environment. Never commit an env file or put a secret in Flutter dart-defines, browser storage, SQL, support logs or a customer form.
6. Sign in with a synthetic test tenant. Open Sandbox → ASP Connection, Connect Wafeq, complete simulated onboarding and approve invoice access for a fictional taxpayer. Refresh; verify API access, then run the provider test cases.
7. Validate receipt recovery, duplicate prevention, simulated delivery, amount comparison and XML evidence. Where webhook verification is enabled, use the appropriate sandbox signing secret, callback and event configuration for that specific test environment. Wafeq sandbox tax reporting events are simulated, not real tax reporting.

## Administrator: live onboarding and release

Wafeq requires separate Live organization configuration, an approved commercial arrangement and the actual taxpayer authorization. Customers appoint their chosen ASP through EmaraTax and approve the integration in the provider portal. Confirm current provider terms and applicability. No Sandbox authorization or test document can be promoted to Live.

- Register the correct HTTPS Live callback: `https://<approved-live-project>.supabase.co/functions/v1/wafeq-live-connect`.
- Securely configure distinct `WAFEQ_LIVE_CLIENT_ID`, `WAFEQ_LIVE_CLIENT_SECRET`, `WAFEQ_LIVE_API_KEY` (live key), and the intended live onboarding switches only after controlled readiness approval.
- Check the real company profile, actual TIN/TRN, seller identity and buyer electronic addresses. Grant only the scopes needed for the workflow. Outgoing authorization and incoming authorization are separate.
- Keep `WAFEQ_LIVE_SUBMISSION_ENABLED`, production credit/incoming accounting gates, and SQL release locks disabled until the independent company-specific, business, tax, reconciliation, access review and actual provider acceptance are complete. A successful practice session is not evidence authorizing live release.
- Existing read-only grants are not automatically upgraded to outgoing grants; supervised authorization review is required. Never replace a working grant without reviewing dependent submissions and recovery.
- Before any first real transmission, verify the correct company, exact source version and amount, approved recipient, verified grant, subscription/entitlement, and explicit confirmation. Recover an uncertain submission by the original reference rather than resending.
- Release the gates only through the existing reviewed production release procedure after acceptance and approval; do not bypass database or environment checks.

## References

- Wafeq ASP Sandbox: https://wafeq-e-invoicing-asp.readme.io/docs/sandbox
- Wafeq setup: https://wafeq-e-invoicing-asp.readme.io/docs/set-up-your-organization
- Wafeq authentication: https://wafeq-e-invoicing-asp.readme.io/docs/authentication
- UAE MoF Accredited Service Providers: https://mof.gov.ae/en/about-us/initiatives/einvoicing/einvoicing-accredited-service-providers-asps/
