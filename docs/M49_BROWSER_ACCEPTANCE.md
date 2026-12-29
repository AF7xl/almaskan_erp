# M49 browser customer acceptance

Baseline: M47 release candidate plus M48 QA-only branch. No release branch or hosted database changes.

## Execution

GitHub Actions run 51063528900 uses Flutter 3.29.3 and ChromeDriver with the real app in headless Chrome. It starts a disposable loopback Supabase instance and installs the reviewed commercial schema. The customer journey uses widget-driven UI interactions, not direct business writes. Only synthetic identity provisioning, an independently MFA-authenticated operator's approval, and a seller profile fixture are set up by API. Read-back API checks independently verify persisted data.

The sequence covers signup form validation (not email delivery), sign-in, registration request, pilot access, tour, customer, project, estimate, quotation, approval, tax invoice, customer LPO, receipt allocation, material costs, statement, reporting, navigation, e-invoice mode switching without sends, narrow layout, and sign-out. A failed assertion blocks subsequent journey stages; missing markers do not count as passed. A separate Chrome component regression job exercises provider fixture interactions and PDF rendering/content checks.

## Limitations

This run is one full customer UI journey, not 50 browser sessions or a full exhaustive UI audit. M48 covered 50 synthetic companies at the backend. Real email delivery is exercised separately by M32; actual provider sandbox checkout/transmission, full administrator browser workflow, physical mobile-device testing, and human visual PDF review remain separate acceptance items. No credentials for live providers, production, or hosted staging are used. No deployment is requested.

Review the run logs and stage artifacts before declaring pass or fixing a defect. Distinguish test harness failures from app defects.
