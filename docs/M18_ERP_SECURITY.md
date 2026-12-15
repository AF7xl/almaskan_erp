# M18 — ERP-wide security and data protection

## 18.1 Inventory and session boundary (2026-12-15)
Hosted read-only catalog audit: 63 public-schema tables, all RLS enabled; 7 views, all security_invoker; no anonymous table or column access checked; no public SECURITY DEFINER or anonymous executable functions returned; all 4 ERP buckets private. Advisor: leaked-password protection disabled; 32 no-policy informational findings correspond to restricted internal tables (review their grants separately; do not open them to clients).
Existing company access policies enforce active admin membership but generally do not validate the auth session. Candidate scripts/m18_session_protection_candidate.sql adds restrictive member, company-access and storage policies; preserves all existing permissive rules and current admin-only model. New private session helper checks auth.sessions, auth.users, anonymous and banned/deleted state. Disposable database run 49548537875 passed M18_REVOKED_SESSION_ERP_HTTP_PASS, M17 release lock baseline and 1,005-row expense regression. Deployed canonical migration 20261215131903_m18_erp_session_protection. Hosted audit confirmed all three restrictive policies and private helper grants (authenticated execute only, no private schema usage, no anonymous or service execute). Post-deployment replay remains pending; earlier replay cancelled by newer CI run.
M20B final wording run 49547528488 failed one test due to previous copy expectation; updated the test to match exact new wording. Final M20B run 49548678466 passed after wording assertion fix. Manual acceptance still open.

## 18.2 Tenant architecture and permissions
Current hosted erp_company_id_check permits only IDs 1 and 2; storage path rules also hard-code those IDs. This is a known SaaS blocker, not a reason to remove constraints without tests. Design tenant-scoped membership, company creation, role rules and isolation tests for additional companies. Preserve current two companies, financial history and numbered documents. Onboarding and subscriptions remain separate.
 
## 18.3 Authentication and account lifecycle
Verify session revocation, password reset and invitation flows; password strength, breached-password prevention, MFA and abuse/rate limiting. Check actual plan/config availability before changing auth. No unrestricted registration until tenant onboarding is approved.

## 18.4 Financial and API integrity
Review write grants, row ownership, immutability, concurrency and idempotency for all core accounting actions. Audit API functions, edge authorization, provider credential isolation, and secret exposure. Preserve M17 production locks.

## 18.5 Files and archive trust
Validate content server-side; restrict uploads and private downloads; preserve immutable document versions. First client-rendered archive is not server attestation. Review file permissions for every new tenant; keep historical originals intact.

## 18.6 Audit and incident response
Design append-only scoped audit events with minimized sensitive data, review access, alerting, retention and support boundaries. No secret values in logs.

## 18.7 Recovery and release gates
Confirm backup coverage including Storage, restore to an isolated environment and reconcile data. Set recovery objectives, verify rollback, dependency review, staged rollout, manual workflow acceptance and operational monitoring. Independent security review before public commercial release.

## M18 progress checkpoint
- M18.2 candidate scripts/m18_additional_tenant_candidate.sql generalizes company IDs and eight storage path policies plus two functions, retaining all existing authorization checks, and removes default company identity from new company inserts. It does not grant company creation or access changes to clients. Third-company signed-token regression in local CI covers denied self-provisioning, foreign project links, cross-company customer writes and reads, branding, project files, quote snapshot and financial report boundaries. Candidate remains undeployed pending tests and wider tenant hard-code review.
- M18.3 client auth gate clears visible workspace immediately on sign-out, invalidates stale refresh requests and rechecks access on resume. Build and manual checks pending. Hosted leaked-password protection is still disabled; available connector has no auth configuration setter. MFA, recovery and account lifecycle not yet implemented. Do not enable public signup or change account policy until onboarding design is verified.
- Existing selected-data restore rehearsal is not a full database or storage recovery test. No new live financial writes, no live ASP changes. Production readiness remains blocked on remaining M18 stages, manual acceptance and onboarding/subscriptions.
