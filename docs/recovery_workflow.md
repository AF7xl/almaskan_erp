# InfitBooks incident recovery and repair

## Owner's safe exercise

In PowerShell in the repository root, stop the previous Flutter run first.
Use the public Sentry DSN from the existing local test project.

```powershell
$env:SENTRY_DSN = Read-Host 'Paste the public Sentry DSN'
.\scripts\start_recovery_test.ps1
```

Chrome opens a separate recovery exercise on port 3004. Docker is not
required. No Supabase calls, real records, provider requests or tax reports
are made. Select each simulated problem and save the fictional invoice.
Expected outcomes:

| Scenario | Result | Issue attempts | Issued |
| --- | --- | ---: | ---: |
| Interrupted read | Recovered | 1 | 1 |
| Lost save response | Recovered from verified committed record | 1 | 1 |
| Temporary interruption before issuance | Recovered after one guarded retry | 2 | 1 |
| Verification unavailable | Stop safely | 1 | 0 |
| Document changed | Stop safely | 1 | 0 |

Search Sentry Issues for `operation:recoveryExercise`, environment local,
including informational events. Similar events may be grouped or suppressed
for one minute. The exercise tests the actual recovery helper with an
in-memory guarded store; it does not establish real database or ASP behavior.
Run `flutter test test/operation_recovery_test.dart` for automated checks.

## Customer recovery

Selected invoice, quotation, expense, payment and financial report reads
retry once for transient errors. No financial insert or external transmission
is replayed. If an acknowledged draft's issuance response fails, query the
same document under its original company/project/record scope; compare
persisted contents, amounts, status and version. A matching issued record
with the next version is success. Only an unchanged original draft permits
one guarded retry after a transient failure. If the result cannot be proven,
retain the editor entries and tell the customer to check the original
register. The register is refreshed when leaving an uncertain editor.
Database permissions, validation and version guards still apply.
No automated write to payment records, VAT calculations, or e-invoicing
submissions is introduced.

## Code defect repair

Sentry monitoring is configured by the owner using the public DSN. Actual
automatic code diagnosis and proposed patches require the organization's
authorized Sentry Seer/GitHub integration and eligible plan. Install from
Sentry Settings > Integrations > GitHub, restrict to the InfitBooks repository,
configure project Seer automation with conservative limits, and verify an
issue using synthetic data first. See
https://docs.sentry.io/integrations/source-code-mgmt/github/ and
https://docs.sentry.io/api/seer/start-seer-issue-fix/.

The repository is public. Do not publish customer incident details, raw
payloads, keys, screenshots, IDs, or test data in issues or pull requests.
Prefer a private repository before connecting real incident automation.
Review the proposed changes, add regression tests, require CI checks and
approve a staged release before production. Do not auto-merge AI fixes or
allow write access to the financial database. The existing CI regression
triage remains separate from runtime monitoring. No Sentry account settings
or paid service have been enabled by this change. No arbitrary bug is
guaranteed to self-repair, including silent calculation or UI behavior errors.
