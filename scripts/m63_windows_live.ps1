param(
    [switch]$Probe,
    [string]$Wrangler = (Join-Path $env:LOCALAPPDATA 'InfitBooks\maintenance-wrangler\node_modules\.bin\wrangler.cmd'),
    [string]$Output = ('m63-live-windows-' + [guid]::NewGuid().ToString('N') + '.json')
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if ($Probe) {
    # Private child process: no credentials from arguments or environment.
    # Fixed project + paths; no redirects, cookies, or raw content in output.
    try {
        $q = [Console]::In.ReadLine() | ConvertFrom-Json
        if ($q.origin -cnotmatch '^https://([a-z0-9-]+\.)?infitbooks-maintenance-staging\.pages\.dev$' -or
            $q.path -cnotin @('/','/erp-release.json','/index.html','/main.dart.js','/flutter_bootstrap.js') -or
            $q.authenticated -isnot [bool]) { throw 'Invalid hosted probe' }
        Add-Type -AssemblyName System.Net.Http
        $handler = [System.Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect = $false
        $handler.UseCookies = $false
        $client = [System.Net.Http.HttpClient]::new($handler)
        $client.Timeout = [TimeSpan]::FromSeconds(30)
        try {
            $client.DefaultRequestHeaders.Add('Cache-Control','no-cache')
            $client.DefaultRequestHeaders.Add('Accept-Encoding','identity')
            if ($q.authenticated) {
                if ($q.id -cnotmatch '^[0-9a-f]{32}\.access$' -or $q.secret -cnotmatch '^[!-~]{1,512}$') { throw 'Invalid Access credential' }
                $client.DefaultRequestHeaders.Add('CF-Access-Client-Id',[string]$q.id)
                $client.DefaultRequestHeaders.Add('CF-Access-Client-Secret',[string]$q.secret)
            }
            $response = $client.GetAsync(($q.origin + $q.path),[System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
            try {
                $status = [int]$response.StatusCode
                $location = $null
                $digest = $null
                if ($response.Headers.Location) { $location = $response.Headers.Location.OriginalString }
                if ($q.authenticated -and $status -eq 200) {
                    $stream = $response.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
                    $hash = [System.Security.Cryptography.SHA256]::Create()
                    try {
                        $buffer = New-Object byte[] 65536
                        $bytes = 0L
                        while (($n = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                            $bytes += $n
                            if ($bytes -gt 100000000) { throw 'Oversize response' }
                            [void]$hash.TransformBlock($buffer, 0, $n, $buffer, 0)
                        }
                        [void]$hash.TransformFinalBlock([byte[]]@(),0,0)
                        $digest = ([BitConverter]::ToString($hash.Hash)).Replace('-','').ToLowerInvariant()
                        $location = $null
                    } finally { $hash.Dispose(); $stream.Dispose() }
                }
                [Console]::WriteLine((@{status=$status;location=$location;digest=$digest} | ConvertTo-Json -Compress))
            } finally { $response.Dispose() }
        } finally { $client.Dispose() }
    } catch {
        [Console]::Error.WriteLine('Windows hosted probe failed; no response details logged.')
        exit 1
    }
    exit 0
}

# Owner-only interactive launcher. An explicit confirmation precedes any credentials.
if ([Console]::IsInputRedirected) { throw 'Run locally in an interactive PowerShell window' }
if (!(Test-Path -LiteralPath $Wrangler -PathType Leaf)) { throw 'Reviewed Wrangler executable not found' }
if (Test-Path -LiteralPath $Output) { throw 'Output already exists' }
Write-Host 'Isolated synthetic maintenance staging ONLY. No ERP production deployment.'
$confirmation = Read-Host 'Confirm exclusive writer, exact isolated policy, temporary tokens. Type VERIFY MAINTENANCE ONLY'
if ($confirmation -cne 'VERIFY MAINTENANCE ONLY') { throw 'Owner confirmation missing' }
try {
    $pages = Read-Host 'Temporary Pages API token' -AsSecureString
    $id = Read-Host 'Access Client ID' 
    $secret = Read-Host 'Access Client Secret' -AsSecureString
    $payload = @{
        confirmation=$confirmation
        pages=[System.Net.NetworkCredential]::new('', $pages).Password
        id=$id
        secret=[System.Net.NetworkCredential]::new('', $secret).Password
    }
    # Local anonymous pipe to the reviewed entry point. No secrets in argv/history/files.
    $payload | ConvertTo-Json -Compress | python -B (Join-Path $PSScriptRoot 'm63_windows_live.py') --wrangler $Wrangler --output $Output
    $code = $LASTEXITCODE
    if (Test-Path -LiteralPath $Output) { Get-Content -LiteralPath $Output }
    exit $code
} finally {
    if ($payload) { $payload.Clear() }
    Remove-Variable pages,id,secret,payload,confirmation -ErrorAction SilentlyContinue
    Write-Host 'Revoke temporary Pages and Access credentials after the rehearsal stops.'
}
