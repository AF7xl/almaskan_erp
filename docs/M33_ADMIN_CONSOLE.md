# M33 — administrator console usability

This UI-only change builds on M32 and retains the MFA operator-only RPCs and
explicit review references. It does not enable hosted signup, change RLS, add
operator powers, deploy, or introduce payment writes.

- Responsive branded sidebar / mobile navigation drawer with labelled routes.
- Overview: actual backend company counts, status distribution, direct links
  to filtered subscriptions and registration/maintenance screens.
- Company/subscription directory: search, status filters, local sorting and
  ten-record pagination. Backend currently returns the first 100 companies;
  the UI explicitly reports the loaded limit. No server-wide search implied.
- Billing: the existing monthly plan and recorded paid-period values; not
  bank cash, net revenue, a live Stripe feed, or a payment entry screen.
- Approval queue: searchable company requests, explicit approve/reject
  confirmation, no approval without review evidence. Trial activation is separate.
- All trial/hold/release actions still use the existing audited operator RPC
  and revision. No customer document, banking, or cross-tenant data exposed.

Admin UI CI runs Flutter analyze and widget regressions on the feature branch.
Do not claim live Stripe, Wafeq, support ticket, or audit-log viewer integration
from this UI. Further backend capabilities need independent authorization,
tenant privacy and acceptance checks.
