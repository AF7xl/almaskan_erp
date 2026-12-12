# Wafeq sandbox OAuth first proof
This is deliberately a standalone loopback test, not a deployed production callback or connected ERP feature. Wafeq supports localhost HTTP callbacks in sandbox. No real company information, documents, production credentials, database changes or writes to invoices.

1. In Sandbox Developer Settings register exactly http://localhost:8765/wafeq/callback.
2. In the repository root on Windows: `py -3 scripts/wafeq_sandbox_oauth.py`.
3. Copy the sandbox client ID and enter the secret at the hidden prompt (not on a command line, chat, screenshot or file).
4. Follow the simulated onboarding and approval using fictional test taxpayer data only.
5. The expected terminal output is WAFEQ_SANDBOX_OAUTH_PASS. Send only that status, never callback URLs, codes or tokens.
6. If the test fails, use a new attempt, never reuse the authorization code. If port 8765 is occupied, close the process using it or coordinate a new registered callback.
7. No tokens are saved. A successful exchange can leave a test grant in Wafeq; remove it from the sandbox portal when finished.

Security: single-use random state, S256 PKCE, callback restricted to IPv4 loopback, no callback logging, fixed sandbox endpoints and minimum read scope. Access token must have sandbox prefix; taxpayer, grant, TIN and external ID must match expected response shape. No auto-retries or HTTP redirects. The test cannot prove production security or actual invoice transmission.

Local tests: `py -3 -m unittest discover -s scripts -p test_wafeq_sandbox_oauth.py`.

Next milestone: after successful proof, implement persistent, tenant-bound OAuth with server-side secret storage, authorized callback state consumption and token rotation in an isolated Supabase test environment. Do not reuse a sandbox taxpayer grant as production identity.

References: https://wafeq-e-invoicing-asp.readme.io/docs/connect-a-taxpayer ; https://wafeq-e-invoicing-asp.readme.io/docs/sandbox ; https://wafeq-e-invoicing-asp.readme.io/docs/authentication
