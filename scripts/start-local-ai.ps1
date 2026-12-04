param(
    [string]$DeviceId = 'RZCTC0THP5Z',
    [switch]$SkipDevice,
    [switch]$RunApp,
    [switch]$RestartAI
)
$ErrorActionPreference = 'Stop'
if ($SkipDevice -and $RunApp) { throw 'RunApp requires a connected phone.' }
$projectDir = Split-Path -Parent $PSScriptRoot
$pythonPath = Join-Path $projectDir '.venv-ai\Scripts\python.exe'
$runtimeDir = Join-Path $projectDir '.runtime'
if (-not (Test-Path -LiteralPath $pythonPath)) { throw 'The Python environment is missing. See docs/LOCAL_SETUP.md.' }
New-Item -ItemType Directory -Path $runtimeDir -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $runtimeDir 'tmp') -Force | Out-Null
$env:TEMP = Join-Path $runtimeDir 'tmp'
$env:TMP = $env:TEMP
$env:PUB_CACHE = Join-Path $projectDir '.pub-cache'

if ($RestartAI) {
    . (Join-Path $PSScriptRoot 'ai-process-identity.ps1')
    $basePythonPath = ''
    $venvConfig = Join-Path $projectDir '.venv-ai\pyvenv.cfg'
    if (Test-Path -LiteralPath $venvConfig) {
        foreach ($configLine in (Get-Content -LiteralPath $venvConfig)) {
            if ($configLine -match '^executable\s*=\s*(.+)$') {
                $basePythonPath = $Matches[1].Trim()
                break
            }
        }
    }
    try {
        $listenerIds = @(Get-NetTCPConnection -ErrorAction Stop |
            Where-Object { $_.LocalPort -eq 8000 -and $_.State -eq 'Listen' } |
            Select-Object -ExpandProperty OwningProcess -Unique)
    } catch {
        throw 'Windows did not allow inspecting port 8000. Run this launcher in your normal PowerShell window. No process was stopped.'
    }
    $verifiedProcesses = @()
    foreach ($listenerId in $listenerIds) {
        $serviceProcess = Get-CimInstance Win32_Process -Filter "ProcessId = $listenerId" -ErrorAction Stop
        $parentProcess = $null
        if ($null -ne $serviceProcess -and
            ([string]$serviceProcess.ExecutablePath).Replace('/', '\') -ine $pythonPath.Replace('/', '\') -and
            $serviceProcess.ParentProcessId -gt 0) {
            $parentProcess = Get-CimInstance Win32_Process -Filter "ProcessId = $($serviceProcess.ParentProcessId)" -ErrorAction Stop
        }
        if (-not (Test-PalmSenseAIProcess -Listener $serviceProcess -ParentProcess $parentProcess `
                -ProjectPythonPath $pythonPath -BasePythonPath $basePythonPath)) {
            throw 'Port 8000 belongs to a process that could not be verified as this project. It was not stopped.'
        }
        $verifiedProcesses += $serviceProcess
    }
    # Verify every listener before stopping any of them. Recheck process identity
    # immediately before stopping, so a reused PID is not treated as the old server.
    foreach ($verifiedProcess in $verifiedProcesses) {
        $currentProcess = Get-CimInstance Win32_Process -Filter "ProcessId = $($verifiedProcess.ProcessId)" -ErrorAction Stop
        if ($null -eq $currentProcess) { continue }
        if ($currentProcess.CreationDate -ne $verifiedProcess.CreationDate -or
            $currentProcess.ExecutablePath -ine $verifiedProcess.ExecutablePath -or
            $currentProcess.CommandLine -cne $verifiedProcess.CommandLine) {
            throw 'The process on port 8000 changed during verification. It was not stopped.'
        }
        Stop-Process -Id $currentProcess.ProcessId -ErrorAction Stop
        Wait-Process -Id $currentProcess.ProcessId -Timeout 10 -ErrorAction SilentlyContinue
    }
}

function Test-AIReady {
    try {
        $health = Invoke-RestMethod -Uri 'http://127.0.0.1:8000/health' -TimeoutSec 2
        return ($health.service_id -eq 'palmsense-graduation-update' -and
            $health.api_version -eq '3.0.0' -and $health.model_ready -eq $true)
    } catch { return $false }
}
if (-not (Test-AIReady)) {
    $existing = $null
    try { $existing = Invoke-RestMethod -Uri 'http://127.0.0.1:8000/' -TimeoutSec 2 } catch {}
    if ($null -ne $existing) {
        throw 'Port 8000 is occupied by another or unready service. Close that service before starting this project.'
    }
    $stdout = Join-Path $runtimeDir 'ai-stdout.log'
    $stderr = Join-Path $runtimeDir 'ai-stderr.log'
    $server = Start-Process -FilePath $pythonPath -ArgumentList @(
        '-B', '-m', 'uvicorn', 'backend_ai.main:app', '--host', '127.0.0.1', '--port', '8000'
    ) -WorkingDirectory $projectDir -WindowStyle Hidden -PassThru `
        -RedirectStandardOutput $stdout -RedirectStandardError $stderr
    Set-Content -LiteralPath (Join-Path $runtimeDir 'ai-server.pid') -Value $server.Id
    $ready = $false
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        if (Test-AIReady) { $ready = $true; break }
        $server.Refresh()
        if ($server.HasExited) { break }
        Start-Sleep -Seconds 1
    }
    if (-not $ready) {
        $server.Refresh()
        if (-not $server.HasExited) { $server.Kill() }
        if (Test-Path -LiteralPath $stderr) { Get-Content -LiteralPath $stderr -Tail 15 | Write-Host }
        throw 'The AI service did not become ready. Check .runtime\ai-stderr.log.'
    }
}
Write-Host 'The new PalmSense AI model is ready.'
$photoStatus = Invoke-RestMethod -Uri 'http://127.0.0.1:8000/health' -TimeoutSec 3
if ($null -eq $photoStatus.photo_analysis) {
    Write-Host 'The server needs a restart to load photo analysis. Use -RestartAI.'
} elseif ($photoStatus.photo_analysis.configured) {
    Write-Host "Photo explanation provider: $($photoStatus.photo_analysis.provider). Access and quota will be checked on the next photo."
} else {
    Write-Host 'Photo analysis awaits a key. Run scripts/configure-photo-ai.ps1 when ready.'
}
if (-not $SkipDevice) {
    $adbPath = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    & $adbPath -s $DeviceId reverse tcp:8000 tcp:8000
    if ($LASTEXITCODE -ne 0) {
        throw 'Reconnect and unlock the phone, allow USB debugging, then run this command again.'
    }
    Write-Host 'Phone connected to the new AI service. Keep USB connected.'
    # The link goes whenever the USB connection resets; a hidden keeper adds it
    # again. One keeper at a time, checked by its command line, not its PID alone.
    . (Join-Path $PSScriptRoot 'phone-link.ps1')
    $keeperPath = Join-Path $PSScriptRoot 'keep-phone-linked.ps1'
    $keeperPidFile = Join-Path $runtimeDir 'phone-link.pid'
    $keeper = $null
    $keeperId = 0
    if ((Test-Path -LiteralPath $keeperPidFile) -and
        [int]::TryParse([string](Get-Content -LiteralPath $keeperPidFile -TotalCount 1), [ref]$keeperId)) {
        $keeper = Get-CimInstance Win32_Process -Filter "ProcessId = $keeperId" -ErrorAction SilentlyContinue
    }
    if (Test-PhoneLinkInvocation $keeper $keeperPath) {
        Write-Host 'The phone link keeper is already running.'
    } else {
        $keeper = Start-Process -FilePath 'powershell.exe' -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$keeperPath`"", '-DeviceId', $DeviceId
        ) -WindowStyle Hidden -PassThru
        Set-Content -LiteralPath $keeperPidFile -Value $keeper.Id
        Write-Host 'If the USB connection resets, the phone link now comes back by itself.'
    }
}
if ($RunApp) {
    Push-Location -LiteralPath $projectDir
    try {
        & flutter run -d $DeviceId --dart-define=PALMSENSE_API_URL=http://127.0.0.1:8000/api/v1
        if ($LASTEXITCODE -ne 0) { throw 'Flutter could not launch. Share the error shown above.' }
    } finally { Pop-Location }
}
