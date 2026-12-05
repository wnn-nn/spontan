# Flutter 3.47 on Windows fails its slash-based CanvasKit route check.
# Serve the two existing SDK assets through its test-directory fallback instead.
# No SDK files are modified; only files created by this script are removed.
$ErrorActionPreference = 'Stop'
$projectRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$flutter = (Get-Command flutter -ErrorAction Stop).Source
$flutterRoot = (Resolve-Path (Join-Path (Split-Path $flutter) '..')).Path
$assetRoot = [IO.Path]::GetFullPath((Join-Path $projectRoot 'test/canvaskit'))
if (-not $assetRoot.StartsWith($projectRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Unexpected test asset path'
}
$createdFiles = @()
$createdDirectories = @()
$testExitCode = 1
Push-Location $projectRoot
try {
    foreach ($directory in @($assetRoot, (Join-Path $assetRoot 'chromium'))) {
        if (-not (Test-Path -LiteralPath $directory)) {
            New-Item -ItemType Directory -Path $directory | Out-Null
            $createdDirectories += $directory
        }
    }
    foreach ($name in @('canvaskit.js', 'canvaskit.wasm')) {
        $target = Join-Path $assetRoot "chromium/$name"
        if (-not (Test-Path -LiteralPath $target)) {
            Copy-Item -LiteralPath (Join-Path $flutterRoot "bin/cache/flutter_web_sdk/canvaskit/chromium/$name") -Destination $target
            $createdFiles += $target
        }
    }
    New-Item -ItemType Directory -Path build -Force | Out-Null
    # Windows PowerShell turns native stderr into ErrorRecords. Preserve the
    # process exit code and print the log even when a test reports a failure.
    $ErrorActionPreference = 'Continue'
    & $flutter test --no-pub --platform chrome --reporter expanded --verbose test/web_camera_session_test.dart @args *> build/camera_chrome_test.log
    $testExitCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    Get-Content -LiteralPath build/camera_chrome_test.log -Tail 24
} finally {
    Pop-Location
    foreach ($file in $createdFiles) {
        if (-not ([IO.Path]::GetFullPath($file)).StartsWith($assetRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Unexpected cleanup path'
        }
        Remove-Item -LiteralPath $file
    }
    [array]::Reverse($createdDirectories)
    foreach ($directory in $createdDirectories) {
        # No recursion: never remove a directory that contains unexpected files.
        if (@(Get-ChildItem -LiteralPath $directory -Force).Count -eq 0) {
            Remove-Item -LiteralPath $directory
        }
    }
}
exit $testExitCode
