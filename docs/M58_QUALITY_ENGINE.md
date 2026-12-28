# M58 quality engine foundation

Candidate branch: qa/m58-quality-engine, based on the deployed M57 staging revision.
No app deployment, live invoice, payment, API credential, or database write.

- Inventory: every top-level Flutter test must be assigned to exactly one of ten groups.
  New or removed tests block the quality run until classified. Nested tests also block.
- Added invoice regressions for standalone 1%, 30%, 99%, 99.99%, 100%, invalid 101%,
  linked 1% prior / 99% remaining, and cumulative 100% completion.
  A prior 1% means another *incremental* 100% is correctly rejected; cumulative
  completion is a different operation. These tests do not establish the reported
  incident's exact cause without the customer's reproduction details.
- Machine protocol failures, skips, missing SDK, timeout, incomplete results and test
  inventory drift cannot be reported as a pass. The engine records module-level
  evidence, not raw errors, secrets, customer identities or logs.
- GitHub workflow runs from the dedicated branch on push, manual dispatch and
  main on push after integration. The nightly 22:00 UTC schedule runs only after
  the workflow is integrated into the default branch and Actions is enabled.
  GitHub schedules can be delayed. No paid services, staging or production connections.
- Report job has issue write access; test job does not. The report is sanitized and
  de-duplicated per run attempt. A failed or blocked module requires investigation;
  it does not prove a production incident. No automatic patch, merge or release.
- Existing M48/M49/M52 synthetic server, browser and billing tests remain separate.
  M59/M60 extend to local database, randomized money cases, real browser navigation,
  sandbox provider adapters and controlled recovery. M61/M62 cover the verified
  remediation/release chain and founder dashboard integration.

Acceptance: Python contract tests, complete inventory, passing new Flutter boundary
checks, full module results and a deliberate synthetic fault proving incident creation.
Do not intentionally introduce a failure into the current staging or production app.
