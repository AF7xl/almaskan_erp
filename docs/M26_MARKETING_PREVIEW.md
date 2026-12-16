# M26 — Marketing preview and controlled access

Public entrypoint: lib/demo_main.dart. It opens the responsive marketing
page (lib/marketing_page.dart) with feature descriptions, planned
AED 399/company/month VAT-inclusive where applicable (ASP fees separate),
guided quotation/project/invoice/payment tour and a fictional interactive
workspace. No backend initialization, account forms, payment collection,
analytics trackers or real-company data submission. Login and trial
buttons explain prelaunch availability rather than simulate real approval.
The preview retains the existing Al Maskan working brand pending written
commercial rights and branding approval. Not published.

Build with flutter build web --release --target lib/demo_main.dart.
Run scripts/check_public_demo.py and M25 package/verify tools on build/web.
Browser acceptance still needs desktop/mobile, navigation, network and
asset checks. Existing demo is an interactive design preview, not feature
parity with the live ERP.

Next: controlled registration on the separate approved commercial backend
with verified email, request review, abuse prevention and an MFA-authorized
operator's explicit provisioning action. A registered Auth identity must
have no tenant access until approved. No automatic free trial activation
or unrestricted signups in the existing internal database. Existing M21
operator-only provision function and M22 trial ledger should be reused,
not weakened. No manual payment system. No live Stripe payments until
licence, business account, verification, security and hosted acceptance.

M25 packaging correction: known generated CanvasKit source maps and
Flutter local build stamp are stripped; arbitrary source maps and secret
files remain refused. New CI must pass before release.
