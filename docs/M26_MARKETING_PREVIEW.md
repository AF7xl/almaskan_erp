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

## Registration candidate and acceptance

scripts/m26_registration_candidate.sql is disposable-only; it is not
a hosted migration. Gate defaults false. Verified Auth session submits
one immutable request per applicant, no company or access on submission.
MFA allowlisted operator reviews up to 100 pending applications. Approval
atomically provisions the tenant using M21; rejection creates no tenant.
Both record actor, timestamp, reference and decision. Exact replay is
non-destructive. Approval does not grant subscription entitlement;
separate explicit M23 trial command is required. No manual billing.

ERP_COMMERCIAL_REGISTRATION is false by default and forbidden on internal
and demo targets. Signup uses Auth email confirmation; no sign-in session
on signup is accepted. Applicant status, operator queue and review
screens are wired only in explicit isolated builds. Browser verification,
confirmed email delivery, rate limits/CAPTCHA, signup restrictions,
retention/privacy notice, legal ownership, separate commercial project
and actual operator enrollment are launch gates. Do not enable public
Auth signup in the current internal project. An applicant's verified
email is visible only to the MFA operator during request review.
The public demo is still intentionally offline; its trial and login
buttons must link only to a separately approved hosted customer origin
when configured. No hosting or account creation performed here.

CI scripts/m26_registration_http_test.py exercises disabled gate,
duplicate requests, signed session isolation, real TOTP review, replay,
unsubscribed access denial, separate trial, rejection. Check actual
results before promotion. UI tests cover password mismatch and pending.

## Customer rehearsal (full ERP, not the public demo)

M26 initial signed MFA registration/approval/trial test passed in database
CI 49765907271. Marketing page, public isolation and compiled release
package passed app CI 49765202371. These are not commercial hosting
acceptance.

On Windows, with Docker Desktop, Node, Python, Flutter and Chrome installed,
from the repository root run:
`powershell -ExecutionPolicy Bypass -File scripts/start_customer_rehearsal.ps1`

This uses only the dedicated local Supabase API at port 54321. It starts
the stack without resetting it or linking a hosted project; creates a
new synthetic confirmed Auth user, managed tenant and trial via trusted
local SQL; verifies entitlement and exact tenant scope via signed API;
then launches the real ERP in Chrome. The terminal displays only the
fresh synthetic login, never a service key. Do not use real company data,
real documents, actual payment cards or real tax identifiers. The local
test bypasses email delivery/approval solely to rehearse the full ERP;
public signup remains off. Test login is not a real customer.
No data sync to hosted systems. Local e-invoice and Stripe live flags
remain off. If the stack is stale or migrations fail, stop and inspect;
do not reset or delete data automatically.

Rehearse settings/profile/numbering and branding, customer, project,
estimate, quotation/revision/approval, LPO, invoice and tax invoice,
payment allocation, material expense, PDF export, report, subscription
status and sign-out. Test a narrow browser as well. Extended signed
new-tenant business journey is wired into CI; check actual results.
Hosted email, browser end-to-end acceptance, production subscription
webhook, real backup/restore and operational security remain launch gates.

## Three local browser previews

Run scripts/start_preview.ps1 -View website, -View admin, or -View erp
from separate PowerShell terminals. Website uses port 3001 (offline demo),
operator port 3002 and real ERP port 3003 (both local Supabase port 54321).
Start the authenticated views sequentially; do not start two Supabase
setup operations at once. The local admin launcher provisions a separate
MFA operator and prints a test authenticator key, plus a pending synthetic
applicant. Add the test key to an authenticator and enter its current code.
Approve the pending applicant and start the trial, then sign into ERP with
that applicant, or use the separately provisioned active trial account.
No actual email verification: local signup stays disabled, identities are
confirmed through the local test harness. Public website login/trial remain
prelaunch placeholders. Hosted sign-up, SMTP and links are not accepted.
No reset, linked DB or hosted changes. Scripts require local dependencies;
Windows launcher is not manually executed in CI. Verify CI for provisioner.
