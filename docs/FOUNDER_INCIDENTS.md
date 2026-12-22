# Founder software health dashboard

Admin > Bugs & errors separates automated GitHub test reports from private
Sentry customer/application error data. Live customers is the default scope;
staging, local and internal tests are separate. Counts cover the most recent
100 matching Sentry issue groups returned for a 14-day query. They are not
comprehensive historical totals; provider occurrence counts can include earlier
events. CI counts cover recognized bot reports among the latest 100 issues.

Sentry status and repair signals are reported, not deployment proof. A proposed
PR, closed report, or marked-resolved issue does not prove a production fix.
The verified-deployed counter is explicitly unavailable until a trusted issue,
CI revision, and approved deployment evidence chain exists. Blockers mean
developer attention, not impossibility. No auto-merge or deployment changes.

## Staging connection (requires owner setup)
1. Create a Sentry organization integration/token with only event:read access,
   limited to the InfitBooks project if supported. Confirm organization slug
   infitbooks, project 4512626756288592 and German region. Do not paste the token
   into chat, source, browser build settings, logs, or GitHub.
2. Set ERP_FOUNDER_SENTRY_READ_TOKEN as a server-side Supabase Edge Function
   secret for the approved staging project. For local acceptance, use an
   ignored local functions environment file. Do not use the DSN as this token.
3. Deploy founder-incidents only to the approved staging project after CI
   passes. No migration is required. Rebuild the private admin package from the
   reviewed commit. Do not deploy the production application.
4. Sign in with the approved MFA admin. Check Live customers separately from
   Local test and compare Sentry issue references/statuses. Check an unapproved
   user and a non-MFA session are denied. Check missing/revoked token shows
   unavailable, not zero. Keep production activation subject to approval.

The Edge Function uses the existing authenticated operator overview RPC, which
requires current approved operator membership, verified MFA and session.
It does not use a service-role key; Sentry is queried only after authorization.
The response includes allowlisted categories/operations, numeric issue IDs,
timestamps, counts, priority and status; no raw event messages or user data.
