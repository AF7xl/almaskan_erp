# Milestone 14 — outgoing e-invoice release checklist

Status: **locked release candidate; not approved for live operations.**

## Engineering acceptance

- [ ] Latest full Flutter analyzer, widget tests, Windows and web release builds pass.
- [ ] Latest disposable SQL migrations, authenticated isolation tests and integrated submission/receipt/lease tests pass.
- [ ] Separate independent reviewer evidence gate passes positive and negative fictional fixtures.
- [ ] Confirm production functions match repository source; verify no real live grants, review evidence or submissions were created during development.
- [ ] Run a fresh security review and resolve relevant findings; review session revocation, secret handling, rate limits, logs, backup and restore.
- [ ] Validate the exact real provider response contracts and XML in the authorized pilot, including rejection, reporting, uncertain receipts and route changes.

## Scope and prerequisites

Initial release covers quote-linked AED standard-rate percentage tax invoices with independently reviewed seller/buyer identity, tax treatment and complete reconciled preceding electronic invoice history. Independent review by a second active company administrator must refer to genuine supporting evidence; no fabricated attestations. Confirm reviewer authority and competence. Unlinked/manual contracts, credit-adjusted history, tax groups, reporting-only and special VAT cases remain blocked or require separate workflows. Review the current MoF guidelines and Wafeq API before activation; do not infer legal compliance from sandbox fixtures.

1. Complete the approved Wafeq live subscription and explicit company outgoing grant. Verify actual registered seller, buyer identity, applicable supply/tax dates, historical invoices and credit records.
2. Complete electronic credit-note and incoming-invoice milestones as scoped for release. Review the reporting-only route and local correction limitations with the provider and tax adviser.
3. Independently approve a least-privilege runtime role design for the locked private RPCs and tables; do not grant broad table writes. The current Edge Functions use the service-role key but the privileged RPCs remain revoked.
4. Verify a controlled pilot, release authorization, monitored recovery and rollback. Keep the database release function returning false and the Edge enable flags disabled until all prerequisites are met. This checklist never enables transmission.

## Scheduler preparation (do not execute before release)

Supabase Cron with pg_net and Vault is the intended mechanism. Configure a unique high-entropy dedicated worker secret in Edge secrets and the same secret securely in Vault, plus the verified project URL. Do not store the service-role key in the scheduler. Enable worker only after permissions and independent release approval. Configure two POST jobs, e.g. every minute with separate tracking and recovery invocations, using the verified project URL plus /functions/v1/wafeq-live-tracking-worker. Header x-erp-tracking-secret carries the dedicated secret, header x-erp-worker-kind is tracking or recovery, and body is {}. No invoice ID or company supplied. Verify pg_net request queue privileges and scheduler logs; never log secrets. One job processes at most one leased item, so measure throughput and adjust cadence/capacity before large-scale use. On incident disable schedules and environment flags, keep durable evidence and never resend uncertain invoices using new identifiers.

References: https://supabase.com/docs/guides/functions/schedule-functions ; https://wafeq-e-invoicing-asp.readme.io/docs/submit-a-document ; https://wafeq-e-invoicing-asp.readme.io/reference/get_submission_receipt_api_v1_submissions_receipt_get ; https://mof.gov.ae/en/about-us/initiatives/einvoicing/ .
