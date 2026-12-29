# Read-only diagnosis of the specific failed synthetic M63 seed.
# No Pages API token, deploy or rollback commands. Never prints credentials or bodies.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http
$seed = 'https://621f134e.infitbooks-maintenance-staging.pages.dev'
$original = 'https://4a050c85.infitbooks-maintenance-staging.pages.dev'
$canonical = 'https://infitbooks-maintenance-staging.pages.dev'
$paths = @('/', '/index.html', '/erp-release.json', '/main.dart.js', '/flutter_bootstrap.js')
function New-ProbeClient {
    $h = [System.Net.Http.HttpClientHandler]::new()
    $h.AllowAutoRedirect = $false
    $h.UseCookies = $false
    $c = [System.Net.Http.HttpClient]::new($h)
    $c.Timeout = [TimeSpan]::FromSeconds(30)
    $c.DefaultRequestHeaders.Add('Cache-Control', 'no-cache')
    $c.DefaultRequestHeaders.Add('Accept-Encoding', 'identity')
    return $c
}
function Get-Digest([byte[]]$bytes) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Get-Asset($c, [string]$url) {
    $r = $c.GetAsync($url).GetAwaiter().GetResult()
    try {
        $status = [int]$r.StatusCode
        $b = $null
        $digest = $null
        if ($status -eq 200) {
            $b = $r.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
            if ($b.Length -gt 1000000) { throw 'Unexpected oversize synthetic file' }
            $digest = Get-Digest $b
        }
        $denied = $status -in @(401,403)
        if (!$denied -and $status -in @(301,302,303,307,308)) {
            $l = $r.Headers.Location
            $denied = $l -and $l.IsAbsoluteUri -and $l.Scheme -ceq 'https' -and
                $l.Host -ceq 'floral-rice-8a98.cloudflareaccess.com' -and
                $l.AbsolutePath.StartsWith('/cdn-cgi/access/login/')
        }
        return @{status=$status;digest=$digest;bytes=$b;denied=[bool]$denied}
    } finally { $r.Dispose() }
}
$id = Read-Host 'Access Client ID'
$secure = Read-Host 'Access Client Secret' -AsSecureString
$secret = [System.Net.NetworkCredential]::new('', $secure).Password
$anon = New-ProbeClient
$auth = New-ProbeClient
try {
    $auth.DefaultRequestHeaders.Add('CF-Access-Client-Id', $id)
    $auth.DefaultRequestHeaders.Add('CF-Access-Client-Secret', $secret)
    foreach ($p in $paths) {
        $a = Get-Asset $anon ($seed + $p)
        Write-Host ('Seed anonymous ' + $p + ': ' + $a.status + ' denied=' + $a.denied)
    }
    $m = Get-Asset $auth ($seed + '/erp-release.json')
    Write-Host ('Seed authenticated manifest: ' + $m.status)
    if ($m.status -ne 200) { return }
    $manifest = [Text.Encoding]::UTF8.GetString($m.bytes) | ConvertFrom-Json
    foreach ($p in @('/', '/main.dart.js','/flutter_bootstrap.js')) {
        $name = if ($p -eq '/') { 'index.html' } else { $p.Substring(1) }
        $expected = $manifest.files.PSObject.Properties[$name].Value
        $f = Get-Asset $auth ($seed + $p)
        $match = $f.status -eq 200 -and $f.digest -and $f.digest -ceq $expected
        Write-Host ('Seed authenticated ' + $p + ': ' + $f.status + ' hash_match=' + [bool]$match)
        if ($name -ceq 'main.dart.js' -and $f.status -eq 200) {
            $marker = [Text.Encoding]::UTF8.GetString($f.bytes) -ceq ('window.maintenanceLabHealthy=true;' + [char]10)
            Write-Host ('Seed semantic marker: ' + $marker)
        }
    }
    $o = Get-Asset $auth ($original + '/')
    $c = Get-Asset $auth ($canonical + '/')
    Write-Host ('Restored original root: ' + $o.status)
    Write-Host ('Restored canonical root: ' + $c.status)
    Write-Host ('Restored root hashes agree: ' + [bool]($o.status -eq 200 -and $c.status -eq 200 -and $o.digest -ceq $c.digest))
} catch {
    Write-Host ('Probe failed: ' + $_.Exception.GetType().Name)
} finally {
    $anon.Dispose()
    $auth.Dispose()
    Remove-Variable secret,secure,id -ErrorAction SilentlyContinue
    Write-Host 'Read-only diagnosis complete. Revoke temporary Access credential.'
}
