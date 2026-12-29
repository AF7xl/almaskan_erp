# M43 marketing site and ERP handoff

The website is standalone and never collects credentials, company documents,
payments or access tokens. The two buttons open the customer ERP with a fixed
intent; the ERP still authenticates the person, verifies email, requests company
details and requires owner approval. A trial link cannot enable registration on
a private staging build or operator console.

## Local complete workflow rehearsal

Use the existing, documented local signup configuration and start the ERP:
```powershell
powershell -ExecutionPolicy Bypass -File scripts/start_preview.ps1 -View erp -ExistingApplicant
powershell -ExecutionPolicy Bypass -File scripts/start_preview.ps1 -View website
```
Run in separate terminals; local mail capture must be configured per M41.
Website opens at 127.0.0.1:3001, trial opens 127.0.0.1:3003/?intent=trial,
login opens 127.0.0.1:3003/?intent=login. After registration, use the test email
confirmation, company application, administrator approval and sign-in process.
Use synthetic data only.

## Hosted release

* Default public/prelaunch package: closed, no live signup or credential collection.
* Explicit private staging website: build with INFIT_MARKETING_STAGING=true;
  Log in opens the existing private staging ERP (Cloudflare Access remains
  required). Free trial is intentionally unavailable there because the reused
  staging database's commercial registration is disabled.
* Future commercial website: after separate approved production ERP, verified
  customer domain, approved legal/disclosure text, email confirmation,
  signup, approval and access acceptance, build with
  INFIT_MARKETING_LAUNCH_APPROVED=true and INFIT_MARKETING_ERP_ORIGIN set to the
  verified HTTPS **customer ERP origin**. Do not use staging, Supabase, admin,
  Pages preview or tunnel addresses. Keep local/staging flags off. Build from
  reviewed source, validate both buttons and browser behavior. Do not publish
  until owner approval. No API key, Sentry token or payment secret in the website.

The existing staging release packaging adds noindex/no-follow headers; preserve
that for all test deployments. A public commercial release requires separately
approved indexing, domain, privacy/terms and contact content. Planned pricing
is not a subscription commitment. The website does not auto-charge during
the free trial; provider agreement/allowances and commercial subscription
activation remain separate. Do not advertise a fixed trial end date until the
ERP entitlement has been configured and verified for the same date.

## Acceptance
- Check desktop/mobile rendering, navigation, CTA transitions, both customer
  intents, no password/payment fields on marketing site, invalid/double intent,
  disabled registration and private operator login.
- Verify email, company request, owner approval, active ERP access, and return
  visitor login. Confirm customer A cannot read customer B data.
- Test no automatic charge; payment and ASP live activation each require their
  own commercial approval and end-to-end acceptance.
