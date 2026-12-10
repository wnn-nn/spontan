$ErrorActionPreference = 'Stop'
$phase5Root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
Push-Location $phase5Root
try {
    $phase5Paths = @(& rg --files backend/src backend/test mobile/lib mobile/test mobile/android mobile/tool) + @('backend/package.json','backend/package-lock.json','mobile/pubspec.yaml','mobile/pubspec.lock','mobile/analysis_options.yaml')
    $phase5Files = @($phase5Paths | Sort-Object -Unique | ForEach-Object {
        [ordered]@{ path=$_.Replace('\','/'); sha256=(Get-FileHash -Algorithm SHA256 -LiteralPath $_).Hash.ToLowerInvariant() }
    })
    $phase5Manifest = [ordered]@{
        base_commit=(& git rev-parse HEAD)
        source='working tree (uncommitted candidate, not a new commit)'
        captured_at=[DateTime]::UtcNow.ToString('o')
        files=$phase5Files
    }
    $phase5Destination = Join-Path $phase5Root 'docs/phase5/CANDIDATE_MANIFEST.json'
    New-Item -ItemType Directory -Force -Path (Split-Path $phase5Destination) | Out-Null
    [IO.File]::WriteAllText($phase5Destination, ($phase5Manifest | ConvertTo-Json -Depth 5) + "`n", [Text.UTF8Encoding]::new($false))
    Get-FileHash -Algorithm SHA256 -LiteralPath $phase5Destination | Select-Object Hash
} finally { Pop-Location }
