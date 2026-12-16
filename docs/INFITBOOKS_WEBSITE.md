# InfitBooks public website — professional product redesign

Working brand: InfitBooks, from projects to payments. White, forest
green, restrained lime accents and precise borders. The site uses
locally bundled Plus Jakarta Sans, licensed under SIL OFL 1.1
(assets/fonts/PlusJakartaSans-OFL.txt; upstream Google Fonts source
blob 0cb13a998ed525ba226d911b10d6c4c4f923a961). No external font
request. Existing ERP font and company-issued documents are unchanged.
The approved brand mark is still a vector interpretation.

## Preview

```powershell
git pull origin main
flutter pub get
powershell -ExecutionPolicy Bypass -File scripts/start_preview.ps1 -View website
```

Website at localhost:3001. No Docker required just to view it.
The site has no demo navigation, fake dashboards or sample records.
Legacy lib/demo_main.dart filename is retained for existing build scripts;
it now builds the public marketing website only, not the full ERP.

Navigation: Features, Solutions, E-invoicing, Pricing and FAQ.
Interactive feature selection and expandable details explain actual product
modules; the workflow and e-invoicing diagrams are educational, not live
transaction data.

Standard is the only plan. Free trial is the primary CTA; no card or payment.
Planned price AED 399/company/month (VAT inclusive where applicable);
subscription checkout is not enabled, ASP fees separate.
No change to trial duration or entitlement rules in this website redesign.

The explicit local website launcher enables INFIT_LOCAL_TRIAL and
opens only the local customer ERP at http://127.0.0.1:3003 when
Start free trial or Log in is pressed. Start that ERP separately
with the existing -View erp launcher; use generated test accounts.
Local Auth self-signup remains disabled, and no actual email is sent.
The public/default build has no customer destination and explains
that registration opens after acceptance. Do not point it at the existing
internal database or activate commercial trial collection without approval.

## E-invoicing

The site describes structured electronic invoice data, supplier-side ASP
validation, buyer-side ASP exchange and applicable FTA reporting; it
distinguishes e-invoices from PDFs and explains reduced re-entry,
validation and status-tracking benefits without guaranteeing compliance.
Official reference: https://mof.gov.ae/en/about-us/initiatives/einvoicing/
InfitBooks is not an ASP. Production acceptance, accredited provider
onboarding and live enablement remain separate gates.

## Acceptance

Check desktop and narrow mobile, feature tabs, full feature details,
pricing, FAQs, e-invoicing explanation and trial/login callbacks.
CI static checks require launch/status disclosures and reject internal
backend markers, demo banner and local trial destination in public build.
Verify latest CI plus manual browser review before deployment. The
customer ERP, operator console and databases are unchanged.
No domain purchase, hosted launch or payment enabled. Naming rights and
trademark clearance remain unconfirmed.
