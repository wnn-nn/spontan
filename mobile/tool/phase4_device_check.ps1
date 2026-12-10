param(
    [ValidateSet('Open','Inspect','Schedule','Edit','RebootSchedule','Reconcile','Read','Delete','Logout','PermissionOn','PermissionOff','Kill','ForceStop')]
    [string]$Action = 'Inspect',
    [string]$Adb = 'C:\Android\platform-tools\adb.exe',
    [string]$Serial = ''
)
$ErrorActionPreference = 'Stop'
$phase4ProbePackage = 'com.spontan.spontan.phase4probe'
$phase4DeviceOptions = @()
if ($Serial) { $phase4DeviceOptions = @('-s', $Serial) }

function Invoke-ProbeAdb {
    param([string[]]$CommandParts)
    $phase4Output = & $Adb @phase4DeviceOptions @CommandParts
    if ($LASTEXITCODE -ne 0 -or ($phase4Output -match 'SecurityException|Permission Denial|^Error:')) {
        throw "ADB failed or was denied for probe action $Action"
    }
    return $phase4Output
}

function Get-ProbeNodes {
    $null = Invoke-ProbeAdb -CommandParts @('shell','uiautomator','dump','/sdcard/phase4-probe-window.xml')
    $phase4Xml = [xml]([string]::Join('', @(Invoke-ProbeAdb -CommandParts @('shell','cat','/sdcard/phase4-probe-window.xml'))))
    return @($phase4Xml.SelectNodes('//node') | Where-Object { $_.package -eq $phase4ProbePackage } | ForEach-Object {
        $phase4Label = if ($_.text) { $_.text } else { $_.'content-desc' }
        if ($phase4Label) { [PSCustomObject]@{ Label = $phase4Label; Bounds = $_.bounds } }
    })
}

function Invoke-ProbeButton {
    param([string]$Label)
    $phase4Node = Get-ProbeNodes | Where-Object { $_.Label -eq $Label } | Select-Object -First 1
    if (-not $phase4Node) { throw "Probe button '$Label' is not visible. Open/unlock the probe first." }
    if ($phase4Node.Bounds -notmatch '^\[(\d+),(\d+)\]\[(\d+),(\d+)\]$') { throw 'Unexpected probe bounds.' }
    $phase4TapX = [int]( ([int]$Matches[1] + [int]$Matches[3]) / 2 )
    $phase4TapY = [int]( ([int]$Matches[2] + [int]$Matches[4]) / 2 )
    $null = Invoke-ProbeAdb -CommandParts @('shell','input','tap',"$phase4TapX","$phase4TapY")
    Start-Sleep -Milliseconds 500
}

$phase4Installed = Invoke-ProbeAdb -CommandParts @('shell','pm','path',$phase4ProbePackage)
if (-not $phase4Installed) { throw 'The isolated probe is not installed.' }

switch ($Action) {
    'Open' { Invoke-ProbeAdb -CommandParts @('shell','am','start','-n',"$phase4ProbePackage/com.spontan.spontan.MainActivity") | Out-Null; Start-Sleep -Seconds 1 }
    'Schedule' { Invoke-ProbeButton 'Schedule 25 seconds' }
    'Edit' { Invoke-ProbeButton 'Edit schedule 90 seconds' }
    'RebootSchedule' { Invoke-ProbeButton 'Reboot schedule 180 seconds' }
    'Reconcile' { Invoke-ProbeButton 'Reconcile history' }
    'Read' { Invoke-ProbeButton 'Mark all read' }
    'Delete' { Invoke-ProbeButton 'Delete event' }
    'Logout' { Invoke-ProbeButton 'Logout and cancel' }
    'PermissionOn' { Invoke-ProbeAdb -CommandParts @('shell','pm','grant',$phase4ProbePackage,'android.permission.POST_NOTIFICATIONS') | Out-Null }
    'PermissionOff' { Invoke-ProbeAdb -CommandParts @('shell','pm','revoke',$phase4ProbePackage,'android.permission.POST_NOTIFICATIONS') | Out-Null }
    'Kill' {
        if (Get-ProbeNodes) { Invoke-ProbeAdb -CommandParts @('shell','input','keyevent','KEYCODE_HOME') | Out-Null }
        Start-Sleep -Milliseconds 700
        Invoke-ProbeAdb -CommandParts @('shell','am','kill',$phase4ProbePackage) | Out-Null
    }
    'ForceStop' { Invoke-ProbeAdb -CommandParts @('shell','am','force-stop',$phase4ProbePackage) | Out-Null }
}
if ($Action -eq 'Inspect') { Get-ProbeNodes | Format-Table -Wrap }
Invoke-ProbeAdb -CommandParts @('logcat','-d','-s','flutter') |
    Select-String -SimpleMatch 'PHASE4_PROBE ' | Select-Object -Last 8
