# Wafeq sandbox validation milestone

1. ASP Connection > Approve invoice permissions. Sign in to the **same fictional taxpayer**. Approve read/write access; no inbound scope requested. Return and refresh connection.
2. Dashboard > Validate sample invoice. The backend sends only a fixed synthetic AED 1,000 net + AED 50 VAT test to /invoices/validate with the exact stored taxpayer and grant IDs and a pk_test_ key. No real invoice or company data is read, no send endpoint is used, and no ERP financial records are written.
3. A pass requires matching invoice ID, valid=true, no errors, complete checks, simulated delivery route and tax invoice type 380. Warning/error codes are returned without provider response bodies. All results are temporary. Any validation errors should be investigated before submissions.

Upgrade retains the current local authorization while the user consents. Same external_id and tin_hint bind the request to the same taxpayer; token exchange checks scope and exact TIN/taxpayer/external ID. Single-use state and PKCE. If Wafeq replaced a grant but the callback failed, the old local grant may no longer work; repeat the approval for the same taxpayer and inspect Wafeq grants if necessary. No automatic revocation or production operation.

References: https://wafeq-e-invoicing-asp.readme.io/docs/authentication ; https://wafeq-e-invoicing-asp.readme.io/docs/connect-a-taxpayer ; https://wafeq-e-invoicing-asp.readme.io/docs/submit-a-document
