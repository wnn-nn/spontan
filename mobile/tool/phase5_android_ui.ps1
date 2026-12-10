param(
    [ValidateSet('Open','Tree','Tap','Text','Back','Screenshot')][string]$Action = 'Tree',
    [string]$Value = '',
    [string]$Serial = ''
)
$ErrorActionPreference = 'Stop'
$phase5Adb = 'C:\Android\platform-tools\adb.exe'
if (-not $Serial) {
    $phase5Devices = @(& $phase5Adb devices | Where-Object { $_ -match '^\S+\s+device$' })
    if ($phase5Devices.Count -ne 1) { throw 'Specify -Serial when there is not exactly one authorized Android device.' }
    $Serial = ($phase5Devices[0] -split '\s+')[0]
}
$phase5Package = 'com.spontan.spontan.phase5qa'
function Invoke-QaAdb([string[]]$Parts) {
    $phase5Result = & $phase5Adb -s $Serial @Parts
    if ($LASTEXITCODE -ne 0 -or ($phase5Result -match 'SecurityException|Permission Denial|^Error:')) { throw 'QA ADB action failed or denied.' }
    return $phase5Result
}
if (-not (Invoke-QaAdb -Parts @('shell','pm','path',$phase5Package))) { throw 'Install the isolated Phase 5 QA APK first.' }
function Get-QaNodes {
    Invoke-QaAdb -Parts @('shell','uiautomator','dump','/sdcard/spontan-phase5-window.xml') | Out-Null
    $phase5Xml = [xml]([string]::Join('', @(Invoke-QaAdb -Parts @('shell','cat','/sdcard/spontan-phase5-window.xml'))))
    return @($phase5Xml.SelectNodes('//node') | Where-Object { $_.package -eq $phase5Package })
}
switch ($Action) {
    'Open' { Invoke-QaAdb -Parts @('shell','am','start','-n',"$phase5Package/com.spontan.spontan.MainActivity") }
    'Tree' { Get-QaNodes | Where-Object { $_.text -or $_.'content-desc' } | ForEach-Object { [PSCustomObject]@{ Text=$_.text; Label=$_.'content-desc'; Bounds=$_.bounds; Class=$_.class } } | ConvertTo-Json -Depth 3 }
    'Tap' {
        $phase5Node = Get-QaNodes | Where-Object { $_.text -eq $Value -or $_.'content-desc' -eq $Value } | Select-Object -First 1
        if (-not $phase5Node -or $phase5Node.bounds -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') { throw 'QA control not visible; unlock/open the QA app.' }
        $phase5X = [int](([int]$Matches[1] + [int]$Matches[3])/2)
        $phase5Y = [int](([int]$Matches[2] + [int]$Matches[4])/2)
        Invoke-QaAdb -Parts @('shell','input','tap',"$phase5X","$phase5Y") | Out-Null
    }
    'Text' {
        if (-not (Get-QaNodes)) { throw 'QA app must be visible before typing synthetic data.' }
        if ($Value -notmatch '^[a-zA-Z0-9@._!%+\-]+$') { throw 'Only synthetic ASCII fixture text is supported.' }
        Invoke-QaAdb -Parts @('shell','input','text',$Value) | Out-Null
    }
    'Back' { if (-not (Get-QaNodes)) { throw 'QA app must be visible.' }; Invoke-QaAdb -Parts @('shell','input','keyevent','KEYCODE_BACK') | Out-Null }
    'Screenshot' {
        if (-not (Get-QaNodes)) { throw 'Only capture the QA app.' }
        if ($Value -notmatch '^[a-zA-Z0-9_-]+$') { throw 'Supply a simple evidence label.' }
        $phase5Evidence = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../.phase4-build/phase5-evidence'))
        New-Item -ItemType Directory -Force -Path $phase5Evidence | Out-Null
        Invoke-QaAdb -Parts @('shell','screencap','-p','/sdcard/spontan-phase5-screen.png') | Out-Null
        Invoke-QaAdb -Parts @('pull','/sdcard/spontan-phase5-screen.png',(Join-Path $phase5Evidence "$Value.png"))
    }
}
