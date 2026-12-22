# Local preview launcher. No hosted database, cloud deployment or real payments.
param([Parameter(Mandatory=$true)][ValidateSet('website','admin','erp')][string]$View, [switch]$ExistingApplicant)
$ErrorActionPreference = 'Stop'
if ($ExistingApplicant -and $View -ne 'erp') { throw '-ExistingApplicant is only for the ERP view.' }
if (-not (Test-Path 'lib/main.dart') -or -not (Test-Path 'supabase/config.toml')) {
    throw 'Run from the almaskan_erp repository root.'
}
if ($View -eq 'website') {
    flutter run -d chrome --web-hostname=127.0.0.1 --web-port=3001 --target lib/demo_main.dart --dart-define=INFIT_LOCAL_TRIAL=true
    if ($LASTEXITCODE -ne 0) { throw 'Website preview failed.' }
    exit
}
if (-not (Select-String -Path 'supabase/config.toml' -Pattern '^project_id = "almaskan_erp_local"$' -Quiet)) {
    throw 'Unexpected local Supabase project.'
}
docker info --format '{{.ServerVersion}}' | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Start Docker Desktop first.' }
npx --yes supabase@2.118.0 start | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Local Supabase start failed.' }
$configJson = (npx --yes supabase@2.118.0 status -o json | Out-String)
if ($LASTEXITCODE -ne 0) { throw 'Local Supabase status failed.' }
$config = $configJson | ConvertFrom-Json
if ($config.API_URL -notin @('http://127.0.0.1:54321','http://localhost:54321')) {
    throw 'Refused nonlocal database.'
}
# A running stack can outlive its checked-out application. Apply only pending
# migrations to the verified local stack; never reset or push to a linked project.
npx --yes supabase@2.118.0 migration up --local
if ($LASTEXITCODE -ne 0) { throw 'Local migrations failed. Do not reset your database.' }
$publicKey = $config.ANON_KEY
if (-not $publicKey) { $publicKey = $config.PUBLISHABLE_KEY }
if (-not $publicKey) { throw 'Local public key missing.' }
# Install candidate only in the dedicated local container, not via linked CLI.
$exists = (docker exec supabase_db_almaskan_erp_local psql -X -qAt -U postgres -d postgres -v ON_ERROR_STOP=1 -c "select (to_regclass('erp_private.registration_gate') is not null)::int;" | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect local registration schema.' }
if ($exists -eq '0') {
    Get-Content -Raw scripts/m26_registration_candidate.sql | docker exec -i supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw 'Local registration candidate failed. Do not reset your database.' }
} elseif ($exists -ne '1') { throw 'Unexpected local schema status.' }
docker exec supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1 -c "update erp_private.registration_gate set enabled=true; notify pgrst, 'reload schema';"
if ($LASTEXITCODE -ne 0) { throw 'Local registration gate could not be prepared.' }
# Founder access and accounts are local-only candidates, NOT hosted migrations.
$founder = (docker exec supabase_db_almaskan_erp_local psql -X -qAt -U postgres -d postgres -v ON_ERROR_STOP=1 -c "select (to_regclass('erp_private.founder_cash_entries') is not null)::int;" | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Could not check local founder schema.' }
if ($founder -eq '0') {
    Get-Content -Raw scripts/m34_founder_candidate.sql | docker exec -i supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw 'Local founder candidate failed. Do not reset your database.' }
} elseif ($founder -ne '1') { throw 'Unexpected founder schema status.' }
# M36 complete subscription candidate, local-only after the M34 guard.
$complete = (docker exec supabase_db_almaskan_erp_local psql -X -qAt -U postgres -d postgres -v ON_ERROR_STOP=1 -c "select (to_regclass('erp_private.saas_complete_periods') is not null)::int;" | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Could not check local complete subscription schema.' }
if ($complete -eq '0') {
    Get-Content -Raw scripts/m36_complete_candidate.sql | docker exec -i supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw 'Local complete subscription candidate failed.' }
} elseif ($complete -ne '1') { throw 'Unexpected complete subscription schema status.' }
$totals = (docker exec supabase_db_almaskan_erp_local psql -X -qAt -U postgres -d postgres -v ON_ERROR_STOP=1 -c "select (position('active_complete' in pg_get_functiondef('erp_private.saas_operations_overview()'::regprocedure))>0)::int;" | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect local founder plan totals.' }
if ($totals -eq '0') {
    Get-Content -Raw scripts/m38_founder_totals_candidate.sql | docker exec -i supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw 'Local founder plan totals failed.' }
} elseif ($totals -ne '1') { throw 'Unexpected local founder totals status.' }
# Pilot grants are enabled only on this verified local stack.
$pilot = (docker exec supabase_db_almaskan_erp_local psql -X -qAt -U postgres -d postgres -v ON_ERROR_STOP=1 -c "select (to_regclass('erp_private.launch_pilot_gate') is not null)::int;" | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect local trial policy.' }
if ($pilot -eq '0') {
    Get-Content -Raw scripts/m44_pilot_candidate.sql | docker exec -i supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1
    if ($LASTEXITCODE -ne 0) { throw 'Local trial policy failed.' }
} elseif ($pilot -ne '1') { throw 'Unexpected local trial policy.' }
docker exec supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1 -c "update erp_private.launch_pilot_gate set enabled=true; notify pgrst, 'reload schema';"
if ($LASTEXITCODE -ne 0) { throw 'Local trial policy could not be enabled.' }
$common = @('--dart-define=ERP_ENV=local','--dart-define=ERP_BACKEND_URL=http://127.0.0.1:54321',"--dart-define=ERP_BACKEND_PUBLIC_KEY=$publicKey",'--dart-define=ERP_COMMERCIAL_REGISTRATION=true','--dart-define=ERP_FOUNDER_PREVIEW=true')
# Optional local error monitoring. Never pass a Sentry auth token into Flutter.
if ($env:SENTRY_DSN) {
    if ($env:SENTRY_DSN -cnotmatch '^https://[a-fA-F0-9]{32}@o[0-9]+\.ingest(?:\.[a-z]{2})?\.sentry\.io/[0-9]+$') {
        throw 'Use the public HTTPS client DSN from your Sentry cloud project.'
    }
    $common += "--dart-define=SENTRY_DSN=$env:SENTRY_DSN"
    if ($env:ERP_SENTRY_TEST -eq 'true') {
        $common += '--dart-define=ERP_SENTRY_TEST=true'
    }
    if (Get-Command git -ErrorAction SilentlyContinue) {
        $revision = git rev-parse --short=12 HEAD 2>$null
        if ($revision -match '^[a-f0-9]{12}$') {
            $common += "--dart-define=ERP_RELEASE=infitbooks@$revision"
        }
    }
}
if ($View -eq 'admin') {
    $configJson | python scripts/m26_rehearse_customer_local.py --operator
    if ($LASTEXITCODE -ne 0) { throw 'Local operator not provisioned.' }
    Remove-Variable configJson,config
    flutter run -d chrome --web-hostname=127.0.0.1 --web-port=3002 @common --dart-define=ERP_OPERATOR_CONSOLE=true
} else {
    if (-not $ExistingApplicant) {
        $configJson | python scripts/m26_rehearse_customer_local.py
        if ($LASTEXITCODE -ne 0) { throw 'Local customer not provisioned.' }
    } else {
        # Install payment rehearsal schema only on the dedicated local DB.
        $bridge = (docker exec supabase_db_almaskan_erp_local psql -X -qAt -U postgres -d postgres -v ON_ERROR_STOP=1 -c "select (to_regclass('erp_private.stripe_test_bindings') is not null)::int;" | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { throw 'Could not verify local payment rehearsal schema.' }
        if ($bridge -eq '0') {
            Get-Content -Raw scripts/m22_stripe_to_erp_local.sql | docker exec -i supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1
            if ($LASTEXITCODE -ne 0) { throw 'Local payment rehearsal schema failed.' }
        } elseif ($bridge -ne '1') { throw 'Unexpected local payment rehearsal schema.' }
        $planBridge = (docker exec supabase_db_almaskan_erp_local psql -X -qAt -U postgres -d postgres -v ON_ERROR_STOP=1 -c "select exists(select 1 from information_schema.columns where table_schema='erp_private' and table_name='stripe_test_bindings' and column_name='amount_fils')::int;" | Out-String).Trim()
        if ($LASTEXITCODE -ne 0) { throw 'Could not inspect local plan payment schema.' }
        if ($planBridge -eq '0') {
            Get-Content -Raw scripts/m37_stripe_complete_candidate.sql | docker exec -i supabase_db_almaskan_erp_local psql -X -q -U postgres -d postgres -v ON_ERROR_STOP=1
            if ($LASTEXITCODE -ne 0) { throw 'Local Complete payment schema failed.' }
        } elseif ($planBridge -ne '1') { throw 'Unexpected local plan payment schema status.' }
        Write-Host 'Use the pending applicant credentials from the admin terminal. No new company created.'
    }
    Remove-Variable configJson,config
    flutter run -d chrome --web-hostname=127.0.0.1 --web-port=3003 @common --dart-define=ERP_DOCUMENT_DESIGNS=true
}
if ($LASTEXITCODE -ne 0) { throw 'Local preview failed.' }


