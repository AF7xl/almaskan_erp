# Sandbox read API check

After the sandbox OAuth approval, generate an organization API key in Wafeq Sandbox > Developer > API keys. It must start with pk_test_. Save as WAFEQ_SANDBOX_API_KEY in Supabase Edge Function Secrets (not client settings or source code). The existing OAuth credentials and recorded authorization are retained. In ERP > E-Invoicing > ASP Connection click Test API access.

The authenticated endpoint verifies the active company administrator, retrieves that company's exact stored taxpayer and grant IDs, and performs GET /ae/v1/invoices?direction=outbound&limit=1&offset=0 using the sandbox key and both headers. Rejects live keys and does not follow redirects. It discards the response body, checks access and connection identity again before returning a coarse status. No invoice contents, provider error bodies or secrets returned. No database writes, submissions or real data involved.

Read API verified means the list request returned HTTP 200 at that time, not that submission or incoming access is granted. Results are in-memory and reset on refresh, company change or restart. 401/403/404 indicates rejected access, not necessarily revoked grant. No automated reconnect or permission escalation. Existing grant has invoices:read only; additional permission and explicit consent are required for future write/inbound milestones.

Reference: https://wafeq-e-invoicing-asp.readme.io/docs/authentication and https://wafeq-e-invoicing-asp.readme.io/reference/list_invoices_endpoint_api_v1_invoices_get
