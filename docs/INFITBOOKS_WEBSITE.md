# InfitBooks public website redesign

Working brand: InfitBooks, from projects to payments. Deep forest green,
lime accent and off-white. Lato is the existing bundled font. The
approved slanted i logo is recreated as a scalable Flutter vector
interpretation; exact production SVG, favicon and legal name clearance
are still needed.

Preview:
```powershell
git pull origin main
flutter pub get
powershell -ExecutionPolicy Bypass -File scripts/start_preview.ps1 -View website
```

Public demo at localhost:3001. No Docker or Supabase required for the
website. Interactive hero switches Overview, Projects, Billing and
Payments using DemoData. The guided tour shows quotation, LPO, invoice
and receipt details from the same fictional records. Navigation, plan
and expandable FAQs work locally. Login and trial CTA explicitly show
prelaunch availability; no forms, real signup, live payment, email or
external backend are added. Full sample workspace opens and returns.
The fictional workspace shares the brand colours. The live ERP, operator
panel, company profiles and issued documents are not rebranded here.

Test desktop and narrow mobile layouts, all dashboard tabs, tour steps,
FAQ, login/trial dialogs and return from the demo. Existing CI verifies
analyzer, widget tests, production web and isolated sample build; new
marketing tests cover desktop interactive state. Do not consider
deployment approved until fresh CI and manual browser acceptance pass.
No purchase or hosted changes.

The existing public domain listing was a user-provided screenshot;
registration, trademark and naming permission remain unconfirmed.
