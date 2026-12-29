# Isolated synthetic exercise. No Docker, database, Wafeq or production access.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path 'lib/recovery_lab.dart')) { throw 'Run from the repository root.' }
$arguments = @('run','-d','chrome','--web-hostname=127.0.0.1','--web-port=3004','--target','lib/recovery_lab.dart','--dart-define=ERP_RECOVERY_LAB=true')
if ($env:SENTRY_DSN) {
    if ($env:SENTRY_DSN -cnotmatch '^https://[a-fA-F0-9]{32}@o[0-9]+\.ingest(?:\.[a-z]{2})?\.sentry\.io/[0-9]+$') { throw 'Invalid Sentry public client DSN.' }
    $arguments += "--dart-define=SENTRY_DSN=$env:SENTRY_DSN"
}
$revision = git rev-parse --short=12 HEAD
if ($revision -match '^[a-f0-9]{12}$') { $arguments += "--dart-define=ERP_RELEASE=infitbooks@$revision" }
flutter @arguments
if ($LASTEXITCODE -ne 0) { throw 'Recovery exercise failed to launch.' }
