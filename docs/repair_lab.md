# Isolated Seer repair exercise

This branch intentionally contains a real empty-list exception in a standalone
synthetic checklist demo. It is NOT a release branch. Do not merge the exercise
or its tests into main or the ERP development branch. No database/provider
calls, credentials, customer information, or invoice data are involved.

Expected red baseline: the normal checklist passes, the empty checklist test
fails. After the AI fix both tests must pass unchanged.

Launch from the lab worktree via scripts/start_repair_test.ps1 with the public
SENTRY_DSN set. Choose Load practice items, then Load empty checklist.
Find operation:repairExercise in Sentry. Ask Seer to analyze the exact lab
release and propose a patch to lib/repair_lab.dart only. If the suggested PR
base is not lab/seer-repair-exercise, do not open/merge the PR. Never weaken the
test or suppress reporting to make the failure disappear. Review the patch and
rerun the regression test; do not deploy or merge into ERP branches.
