$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'phone-link.ps1')
function Assert-Link {
    param([string]$Name, $Actual, [bool]$Expected)
    if ($Actual -ne $Expected) { throw "Phone link test failed: $Name" }
}
Assert-Link 'rule present' (Test-PhoneLinked @('UsbFfs tcp:8000 tcp:8000')) $true
Assert-Link 'rule after the serial' (Test-PhoneLinked @('RZCTC0THP5Z  tcp:8000 tcp:8000 ')) $true
Assert-Link 'among other rules' (Test-PhoneLinked @('UsbFfs tcp:5000 tcp:5000', 'UsbFfs tcp:8000 tcp:8000')) $true
Assert-Link 'no rules' (Test-PhoneLinked @()) $false
Assert-Link 'no output' (Test-PhoneLinked $null) $false
Assert-Link 'other phone port' (Test-PhoneLinked @('UsbFfs tcp:8001 tcp:8000')) $false
Assert-Link 'longer port' (Test-PhoneLinked @('UsbFfs tcp:18000 tcp:18000')) $false

$script = 'C:\Example\PalmSense\scripts\keep-phone-linked.ps1'
function New-ProcessFixture {
    param([string]$Name, [string]$CommandLine)
    return [pscustomobject]@{ Name = $Name; CommandLine = $CommandLine }
}
Assert-Link 'quoted keeper' (Test-PhoneLinkInvocation (New-ProcessFixture 'powershell.exe' `
    "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" -DeviceId RZCTC0THP5Z") $script) $true
Assert-Link 'unquoted keeper' (Test-PhoneLinkInvocation (New-ProcessFixture 'powershell.exe' `
    "powershell.exe -file $script") $script) $true
Assert-Link 'another copy' (Test-PhoneLinkInvocation (New-ProcessFixture 'powershell.exe' `
    'powershell.exe -File "C:\Other\scripts\keep-phone-linked.ps1"') $script) $false
Assert-Link 'path inside a command' (Test-PhoneLinkInvocation (New-ProcessFixture 'powershell.exe' `
    "powershell.exe -Command `"Get-Item $script`"") $script) $false
Assert-Link 'not PowerShell' (Test-PhoneLinkInvocation (New-ProcessFixture 'notepad.exe' `
    "notepad.exe -File `"$script`"") $script) $false
Assert-Link 'process gone' (Test-PhoneLinkInvocation $null $script) $false
Write-Host 'Phone link tests passed.'
