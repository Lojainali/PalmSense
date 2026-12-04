# Keeps the phone's USB link to the local server. The phone loses its
# `adb reverse` rule whenever its USB connection resets (the PC sleeping, the
# cable moving) while the server keeps running, and Home then shows no weather
# or scans. This adds the rule again within a few seconds of the phone coming
# back. start-local-ai.ps1 starts it hidden, one copy at a time
# (.runtime\phone-link.pid); each relink is logged in .runtime\phone-link.log.
param(
    [string]$DeviceId = 'RZCTC0THP5Z',
    [int]$IntervalSeconds = 5
)
# adb writes to stderr while the phone is away; that must not stop the loop.
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot 'phone-link.ps1')
$adbPath = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$logPath = Join-Path (Split-Path -Parent $PSScriptRoot) '.runtime\phone-link.log'
function Write-LinkLog([string]$Text) {
    Add-Content -LiteralPath $logPath -Value ('{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $Text)
}
Write-LinkLog "keeping $DeviceId linked to port 8000"
while ($true) {
    # Fails while the phone is unplugged, locked out or unauthorized; try again next round.
    $rules = @(& $adbPath -s $DeviceId reverse --list 2>$null)
    if ($LASTEXITCODE -eq 0 -and -not (Test-PhoneLinked $rules)) {
        & $adbPath -s $DeviceId reverse tcp:8000 tcp:8000 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-LinkLog 'linked again' } else { Write-LinkLog 'could not link; is USB debugging allowed?' }
    }
    Start-Sleep -Seconds $IntervalSeconds
}
