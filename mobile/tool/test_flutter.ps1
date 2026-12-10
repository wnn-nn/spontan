# Menjalankan Flutter VM test di Windows dengan memastikan loopback 127.0.0.1/localhost
# tercatat pada NO_PROXY (tanpa mengubah atau menonaktifkan proxy eksternal yang berlaku)
# agar koneksi WebSocket lokal flutter_tester tidak ditolak 403.
$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Add-LoopbackNoProxy {
    param([string]$Current)
    $entries = @()
    if (-not [string]::IsNullOrWhiteSpace($Current)) {
        $entries = @($Current -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    foreach ($hostEntry in @('127.0.0.1', 'localhost')) {
        if ($entries -notcontains $hostEntry) {
            $entries += $hostEntry
        }
    }
    return ($entries -join ',')
}

$mergedNoProxy = Add-LoopbackNoProxy -Current ($env:NO_PROXY, $env:no_proxy | Where-Object { $_ } | Select-Object -First 1)
$env:NO_PROXY = $mergedNoProxy
$env:no_proxy = $mergedNoProxy

$flutterArgs = @('test', '--no-pub', '--concurrency=1') + $args
Push-Location $projectRoot
try {
    & flutter @flutterArgs
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
