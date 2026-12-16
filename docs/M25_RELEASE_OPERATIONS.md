# M25.3–5 — Release, alerting and recovery acceptance

## Commercial policy (owner decision)

Hosted web SaaS first. No manual bank-transfer subscription system.
No paid subscription before appropriate business licence, commercial
rights, business banking and Stripe account verification. Stripe test
mode only until separately approved; no live checkout or provider
transmission. Controlled free-trial access only after safety, licensing
and data protection review. Registration alone grants no access.
Email and ChatGPT alerts only; no WhatsApp.

## M25.3: release approval

The ERP release approval rehearsal workflow is manual, owner AF7xl,
main only, explicit exact revision plus REVIEW-DEMO. It checks a
successful exact-revision application validation and creates an
isolated fictional demo artifact (seven-day retention). It has no
deployment token, no production job, no database access, no payments.
This is deliberately not production approval. GitHub Actions must
actually execute a rehearsal and the owner must verify the artifact.

Production release remains blocked until:
- Hosting and separate backend identities approved and provisioned.
- Repository ownership, commercial IP and visibility reviewed.
- Protect main and deployment workflow changes; configure a GitHub
  Environment named production with required reviewer(s), main-only
  branch rule and restrict administrative bypass where supported.
  Do not assume required reviewers work on private Free repositories.
  If unsupported, require a separately controlled manual provider
  release by the owner; never downgrade to automatic push deployment.
- Build exact approved commit against verified production project;
  run application AND database checks on that revision, and isolated
  hosted acceptance; verify immutable artifact identity and checksum.
- Require independent review for security/financial/database changes.
  Approval is not permission for arbitrary migrations or live flags.
- Release via environment-scoped least-privilege credentials, only
  after approval in Actions > deployment run > Review deployments.
  Owner must verify the actual protection settings and a test approval.
  Ordinary push builds never deploy. No production secrets in Git,
  frontend bundles, public artifacts or workflow logs.

## M25.4: monitoring

CI failures create sanitized GitHub reports assigned to owner.
Verify actual email delivery and human acknowledgment; existing hourly
security watch is supplementary. Check exact automation configuration
rather than assuming it was updated. No production crash collector yet.
m25_host_health.py checks HTTPS entrypoint, expected release identity
and selected security headers without credentials or redirects. It is
not an uptime SLA, full browser test, API check, or authenticated
operator/staging access probe. Configure a fixed approved origin,
expected revision and private monitoring after hosting; never pass
customer-supplied URLs. A restricted endpoint needs a separately
designed authenticated probe. Alert on failure or absent monitoring;
deduplicate repeated incidents, notify on recovery. Remote diagnostics
must redact financial data, identifiers, tokens, exception strings and
URLs. Do not publish raw runtime logs or automatically repair production.

## M25.5: recovery and rollback

The release verifier checks exact target/revision and the entire file
set against its SHA-256 manifest; trusted artifact provenance and
approval are separately mandatory. A manifest by itself is not a
signature. Keep last known-good approved releases in restricted durable
storage before replacing any deployment. Rehearse reverting web assets
and checking the restored revision. Do not roll back incompatible
database changes by blindly reverting code. Use expand/contract schema
changes; freeze affected writes if compatibility or data integrity is
uncertain. No destructive automatic database rollback.

Follow M18_OPERATIONS_RUNBOOK.md for database AND Storage backups.
Supabase database backups exclude actual Storage objects. Choose
approved encryption/key custody, private isolated recovery target,
retention and schedule; no customer backups in public GitHub.
Proposed initial recovery targets RPO 24h / RTO 8h, not an SLA.
Exercise restore, reconcile financial totals, permissions, object
hashes and auth; disable integrations in recovery. Record measured
results. Actual offsite encrypted backups, restore acceptance and
provider rollback are launch blockers until infrastructure exists.

## Evidence and boundaries

M25.1 application CI 49750106782 and M25.2 CI 49750569690 passed both
application and Windows jobs. Subsequent changes require fresh CI.
No paid resource, production deployment, real account, customer data,
live Stripe or ASP operation created by these changes.
