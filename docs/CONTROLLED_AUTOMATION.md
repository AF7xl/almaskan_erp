# Controlled InfitBooks maintenance activation

Status: proposed code and synthetic checks only. No hosting deployment, live
database write, automatic merge, or paid plan change.

## Issue-triggered Seer configuration

Sentry project **infitbooks**, ID **4512626756288592**, has GitHub linked.
Auto-Iterate on PRs was enabled and verified in the Sentry UI on Dec 19.
Branch override was reported unsupported; the temporary override was removed.
A lab patch proposed by Seer was applied by ChatGPT and the unchanged
regression tests passed in GitHub PR #8 (run 50478138742). This is not proof
of automatic Seer-created PRs.

The current Sentry UI does not expose existing-project scan/tuning controls.
Use the official project API with a short-lived user token scoped to
`project:read` and access to this project; do not paste it into chat, a file,
a GitHub secret, a shell command line, or a commit. Check current Seer plan and
usage limits first. In a trusted local checkout of this revision:

```powershell
python scripts/m24_configure_seer.py
python scripts/m24_configure_seer.py --apply
```

The script uses the official German-region API domain (`de.sentry.io`) for
this EU-hosted project, denies redirects, and verifies project identity. If
the organization changes region, review the endpoint before running it.

The first command is read-only. The second requires a typed confirmation,
secure local token prompt, verifies the exact project, updates only the two
documented settings at a conservative low level, and independently reads back.
It refuses to downgrade stronger existing tuning. If settings are missing,
access is denied, or verification fails, stop rather than assuming success.
Revoke the temporary token after use. See official documentation:
https://docs.sentry.io/api/projects/update-a-project/
and https://docs.sentry.io/api/projects/retrieve-a-project/.

Owner's read-only API result: `seerScannerAutomation: true`,
`autofixAutomationTuning: medium`. Existing stronger tuning was retained; no
write was needed. Confirm usage limits and revoke the temporary token. The
settings readback is not evidence of automatic issue execution.

INFIT_SEER_SETTINGS_VERIFIED confirms settings only, not automatic PR
creation or a real incident repair. Observe a genuine eligible new incident;
verify its proposed patch, CI, scope, and reviewer. No automatic merge.
Do not publish raw incidents or customer data to the public repository.

## Production approval rehearsal (no deployment)

The GitHub environment **infitbooks-production** was created and its settings
verified in AF7xl/almaskan_erp Settings → Environments on Dec 19. Recheck
before release. Required configuration:

- Required reviewer: AF7xl only (founder).
- Selected deployment branches and tags: branch **main** only, no tag rules.
- Disallow administrator bypass of protection rules.
- Do not add credentials yet. Keep production deployment disabled.
- As a sole founder it is acceptable to approve a manually initiated
  rehearsal yourself; when a separate release operator exists, enable
  prevent self-review and have the operator initiate deployment.

The code verifies the exact repository, branch, full main SHA, owner reviewer
identity, main-only environment policy, and the latest exact-revision successful
application and database CI runs. The UI administrator-bypass setting must be
independently verified; the REST response does not reliably establish it.
If environment lookup, checks, or branch policy is unavailable, preflight fails.

After integrating the reviewed changes into main (not before), run both
validation workflows on that exact SHA if the database workflow's path filter
did not trigger. Then run **InfitBooks approval rehearsal (no deployment)**
from main, input the reviewed full SHA, verify the workflow pauses before the
environment job, reject one run and check it stops; rerun and approve one run
explicitly, checking the outcome. Do not use this dry run as a substitute for
staging deployment plus rollback. No production command is present. The
environment job runs the same preflight again to catch stale revisions.

GitHub environment restrictions are independent of this workflow and must be
configured before any deployment secrets are added. Require branch protection
and appropriate reviews on main before enabling autonomous PR generation;
CI and repository owner review do not prove semantic safety. If repository
visibility or plan changes, reverify support for required reviewers. Do not
enable auto-merge or bypasses. Any actual production hosting workflow must use
the same protected environment, exact revision, reviewed staging evidence,
and an approved rollback path.
