# M18 — ERP-wide security and data protection

## 18.1 Inventory and session boundary (2026-12-15)
Hosted read-only catalog audit: 63 public-schema tables, all RLS enabled; 7 views, all security_invoker; no anonymous table or column access checked; no public SECURITY DEFINER or anonymous executable functions returned; all 4 ERP buckets private. Advisor: leaked-password protection disabled; 32 no-policy informational findings correspond to restricted internal tables (review their grants separately; do not open them to clients).
Existing company access policies enforce active admin membership but generally do not validate the auth session. Candidate scripts/m18_session_protection_candidate.sql adds restrictive member, company-access and storage policies; preserves all existing permissive rules and current admin-only model. New private session helper checks auth.sessions, auth.users, anonymous and banned/deleted state. Disposable database run 49548537875 passed M18_REVOKED_SESSION_ERP_HTTP_PASS, M17 release lock baseline and 1,005-row expense regression. Deployed canonical migration 20261215131903_m18_erp_session_protection. Hosted audit confirmed all three restrictive policies and private helper grants (authenticated execute only, no private schema usage, no anonymous or service execute). Post-deployment replay remains pending; earlier replay cancelled by newer CI run.
M20B final wording run 49547528488 failed one test due to previous copy expectation; updated the test to match exact new wording. Final M20B run 49548678466 passed after wording assertion fix. Manual acceptance still open.

## 18.2 Tenant architecture and permissions
Original hosted company and file constraints permitted only IDs 1 and 2. Migration 20261215132357_m18_controlled_additional_tenants is deployed after third-company signed JWT acceptance (run 49549756715). Explicit additional company IDs are supported; ordinary users cannot create companies or grant access. Design tenant-scoped membership, company creation, role rules and isolation tests for additional companies. Preserve current two companies, financial history and numbered documents. Onboarding and subscriptions remain separate.
 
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
- M18.2 candidate scripts/m18_additional_tenant_candidate.sql generalizes company IDs and eight storage path policies plus two functions, retaining all existing authorization checks, and removes default company identity from new company inserts. It does not grant company creation or access changes to clients. Third-company signed-token regression in local CI covers denied self-provisioning, foreign project links, cross-company customer writes and reads, branding, project files, quote snapshot and financial report boundaries. Deployed and hosted catalog verified; original two companies preserved. Wider client and role design remains part of onboarding.
- M18.3 client auth gate clears visible workspace immediately on sign-out, invalidates stale refresh requests and rechecks access on resume. Auth gate resume/sign-out build passed in run 49549896946; manual checks remain. Hosted leaked-password protection is still disabled; available connector has no auth configuration setter. MFA challenge and gated local enrollment are implemented. Server enforcement candidate passed genuine local TOTP enrollment and password-only denial in run 49558795150; deployment remains gated on final app verification and owner recovery acceptance. Do not enable public signup or change account policy until onboarding design is verified.
- Existing selected-data restore rehearsal is not a full database or storage recovery test. No new live financial writes, no live ASP changes. Production readiness remains blocked on remaining M18 stages, manual acceptance and onboarding/subscriptions.

## Latest verified checkpoint
- Core audit migration 20261215132934_m18_core_audit_events deployed after signed JWT regression. Hosted catalog verified 22 triggers, RLS, company admin SELECT, no client/anonymous/service-role writes. Audit is metadata only, not historical backfill or a tamper-proof external log. 
- Run 49558795150 passed revoked-session, third tenant, audit, MFA, private-file recovery, selected-data restore and deployed security baseline. Run 49551291587 passed client file validation and both release builds. These are disposable synthetic tests, not a hosted disaster recovery attestation.
- Sandbox session gate mock regression passed in run 49558808631. Hosted Edge Function remains on previous version; do not claim deployed until comparing the hosted bundle, deploying only the verified change, and checking denial without submitting documents.
- Run 49558808631 failed app compilation because TOTP enrollment can be null. Commit edabcc4747ba49b5099220a0cd1c0d7a601cd1c8 handles null explicitly and cleans up only a confirmed unverified factor. Latest app CI must pass.

## Required owner-controlled release gates
1. Hosted Auth: confirm TOTP enrollment and verification settings; enable breached-password protection if supported by plan; verify password policy, email recovery, abuse limits and test account recovery. Do not enroll production admins until a verified recovery path and compatible client are available. Do not turn on unrestricted signup.
2. Files: enforce server-side quarantine, inspect actual bytes, scan for malware using a private approved scanner, and promote only clean objects. Client signature/dimension/EOF checks and Storage MIME/size limits do not establish clean content. No external scanning service selected; do not transmit customer files to third parties without approval. Existing archived documents remain read-only and accessible through their existing controls.
3. Monitoring: designate owner, alert destinations and escalation policy; verify delivery for a synthetic security event; review audit retention and restricted access. CI drift checks are not continuous production alerts.
4. Recovery: verify hosted backup schedule and retention; export Storage bytes separately, protect encryption keys, restore to an isolated target with all live integrations disabled; reconcile row counts, fiscal balances, audit events and file hashes; test login and tenant permissions. Never restore over the live project for a test. Confirm recovery objectives with owner and record measured results.
5. Security release: independent review, full manual workflow acceptance, client upgrade/rollback plan. Keep all M17 live submission flags false until separate approval. M18 stays open until these are actually verified.
