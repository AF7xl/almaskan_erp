# M61: controlled diagnosis, repair, promotion and rollback (QA candidate)

Parent: verified M58–M60 commit e8341e8dd2c6fd410692447d3bf6bf78787d14ba.
Isolated candidate branch: qa/m61-controlled-maintenance; do not merge or deploy
without founder approval. M62 health dashboard is not part of this milestone.

## Automatic decision path
1. M58/M59–M60 report fixed statuses and GitHub issues without raw customer data.
2. The M61 read-only workflow_run intake, **after reviewed integration into the
   default branch**, reads only the same-repository main run and its exact
   revision/attempt. Unknown/incomplete evidence is blocked or routed for
   investigation. Financial, e-invoicing, payment, auth or company-isolation
   failures require founder and technical review.
3. An exact, reviewed QA-only recipe may be reproduced; a failed-file name
   alone is not authorization to change it. The replay uses the actual
   historical selector mismatch from the earlier M58 run, hashes both
   original and already-approved corrected bytes, and requires a real
   failing Flutter machine-protocol assertion before changing two test
   selectors. It retains all other tests and assertions.
4. Run the repaired test natively and in Chrome; both must pass all three
   cases, no skips. Any unexpected source, error, missing evidence, or
   failed test blocks the candidate. Evidence includes a narrowly scoped
   historical patch and status only. The tested checkout is restored.
5. Unknown defects (including arbitrary Seer proposals) remain manual review.
   M50's optional Seer integration is not automatically activated by M61.
   This replay is not a claim that arbitrary product bugs can self-repair.

## Controlled release and recovery
- The rehearsal requires exact successful repair evidence and checks SHA-256
  release manifest/contents using M25's verifier. A synthetic approval is
  bound to the demo's exact revision and digest; missing approval, mismatched
  target/digest and missing/failed checks stop promotion.
- A disposable local release pointer is switched atomically. A real loopback
  HTTP request verifies the active web content. An intentionally unhealthy
  demo must automatically restore the verified previous artifact and pass
  another smoke request. An independent healthy demo must promote.
- Tests check tampering, stale/incorrect approval, missing checks and damaged
  rollback baseline. This is a synthetic rehearsal, not a provider deployment
  or a real founder approval. No database or storage mutation/rollback exists.
- Hosted deployment stays behind M25's production release preflight, exact
  reviewed commit, staging acceptance, protected environment and real founder
  approval. Before any live automatic release, extend/verify the actual
  production release gate with M58–M61 evidence and conduct a private staging
  promotion plus rollback. No provider tokens or deploy command in this branch.
  No automatic merge, commercial activation, or financial-record mutation.

## Verification
The M61 candidate workflow runs policy tests, the M50 and M25 guard checks,
the historical real failure → repair → native + Chrome retest, and the local
release/rollback rehearsal. It uploads only sanitized evidence, never customer
data or raw logs. A green workflow verifies the scoped candidate/rehearsal;
real runtime incident intake, general AI repairs and hosted rollout must be
separately activated and exercised after review.
