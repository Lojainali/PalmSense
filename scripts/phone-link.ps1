# Pure checks for the phone link keeper: no process or device is touched here.
function Test-PhoneLinked {
    param([string[]]$ReverseRules, [int]$Port = 8000)
    # `adb reverse --list` prints one rule per line, such as "UsbFfs tcp:8000 tcp:8000".
    $rule = "tcp:$Port tcp:$Port"
    foreach ($line in @($ReverseRules)) {
        if ((([string]$line -replace '\s+', ' ').Trim()) -match "(^| )$([regex]::Escape($rule))$") { return $true }
    }
    return $false
}

function Test-PhoneLinkInvocation {
    param($ProcessInfo, [string]$ScriptPath)
    if ($null -eq $ProcessInfo -or [string]$ProcessInfo.Name -ine 'powershell.exe') { return $false }
    # Only this project's keeper counts: the script must be the -File argument.
    if ([string]$ProcessInfo.CommandLine -notmatch '(?i)\s-File\s+(?:"([^"]+)"|(\S+))') { return $false }
    $running = if ($Matches[1]) { $Matches[1] } else { $Matches[2] }
    return ($running.Replace('/', '\') -ieq $ScriptPath.Replace('/', '\'))
}
