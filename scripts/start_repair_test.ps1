# Synthetic, isolated local exercise only. Requires no Docker or database.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path 'lib/repair_lab.dart')) { throw 'Run from the lab worktree.' }
$branch = git branch --show-current
if ($branch -ne 'lab/seer-repair-exercise') { throw 'Use only the dedicated repair lab branch.' }
if (-not $env:SENTRY_DSN -or $env:SENTRY_DSN -cnotmatch '^https://[a-fA-F0-9]{32}@o[0-9]+\.ingest(?:\.[a-z]{2})?\.sentry\.io/[0-9]+$') {
    throw 'Set the public Sentry client DSN first.'
}
$revision = git rev-parse --short=12 HEAD
if ($revision -notmatch '^[a-f0-9]{12}$') { throw 'Cannot determine the test release.' }
flutter run -d chrome --web-hostname=127.0.0.1 --web-port=3005 --target lib/repair_lab.dart --dart-define=ERP_REPAIR_LAB=true "--dart-define=SENTRY_DSN=$env:SENTRY_DSN" "--dart-define=ERP_RELEASE=infitbooks@$revision"
if ($LASTEXITCODE -ne 0) { throw 'Repair exercise failed to launch.' }
