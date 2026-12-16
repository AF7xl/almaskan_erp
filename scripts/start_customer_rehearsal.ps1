# Local customer rehearsal only. Do not use production credentials.
# Requires Docker Desktop, Node/npm, Python and Flutter already installed.
$ErrorActionPreference = 'Stop'
if (-not (Test-Path 'supabase/config.toml') -or -not (Test-Path 'lib/main.dart')) {
    throw 'Run from the almaskan_erp repository root.'
}
if (-not (Select-String -Path 'supabase/config.toml' -Pattern '^project_id = "almaskan_erp_local"$' -Quiet)) {
    throw 'Unexpected Supabase local project.'
}
docker info --format '{{.ServerVersion}}' | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Start Docker Desktop first.' }
# Starts the dedicated local stack; does not reset or link any database.
npx --yes supabase@2.118.0 start | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Local Supabase start failed.' }
$configJson = (npx --yes supabase@2.118.0 status -o json | Out-String)
if ($LASTEXITCODE -ne 0) { throw 'Local Supabase status failed.' }
$config = $configJson | ConvertFrom-Json
if ($config.API_URL -notin @('http://127.0.0.1:54321','http://localhost:54321')) {
    throw 'Refused nonlocal database.'
}
$publicKey = $config.ANON_KEY
if (-not $publicKey) { $publicKey = $config.PUBLISHABLE_KEY }
if (-not $publicKey) { throw 'Local public key missing.' }
$configJson | python scripts/m26_rehearse_customer_local.py
if ($LASTEXITCODE -ne 0) { throw 'Synthetic customer not provisioned.' }
# Never pass the local service role or secret into Flutter.
Remove-Variable configJson,config
Write-Host 'Opening the full ERP locally. Use the synthetic login shown above.'
flutter run -d chrome --web-hostname=127.0.0.1 --web-port=3000 --dart-define=ERP_ENV=local --dart-define=ERP_DOCUMENT_DESIGNS=true "--dart-define=ERP_BACKEND_URL=http://127.0.0.1:54321" "--dart-define=ERP_BACKEND_PUBLIC_KEY=$publicKey"
if ($LASTEXITCODE -ne 0) { throw 'Local web app failed to start.' }
