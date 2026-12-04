$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'ai-process-identity.ps1')
$projectPython = 'C:\Example\PalmSense\.venv-ai\Scripts\python.exe'
$basePython = 'C:\Example\Python\python.exe'
$created = [datetime]'2026-10-18T07:00:00'
function New-ProcessFixture {
    param([int]$ProcessId, [int]$ParentProcessId, [string]$Path, [datetime]$Created)
    return [pscustomobject]@{
        ProcessId = $ProcessId
        ParentProcessId = $ParentProcessId
        ExecutablePath = $Path
        CommandLine = '"' + $Path + '" -B -m uvicorn backend_ai.main:app --host 127.0.0.1 --port 8000'
        CreationDate = $Created
    }
}
function Assert-Ownership {
    param([string]$Name, $Listener, $ParentProcess, [bool]$Expected)
    $actual = Test-PalmSenseAIProcess -Listener $Listener -ParentProcess $ParentProcess -ProjectPythonPath $projectPython -BasePythonPath $basePython
    if ($actual -ne $Expected) { throw "Ownership test failed: $Name" }
}
$launcher = New-ProcessFixture 100 10 $projectPython $created
$child = New-ProcessFixture 101 100 $basePython ($created.AddSeconds(1))
Assert-Ownership 'direct project listener' $launcher $null $true
Assert-Ownership 'verified base-python child' $child $launcher $true
Assert-Ownership 'missing parent' $child $null $false
Assert-Ownership 'unrelated venv' $child (New-ProcessFixture 100 10 'C:\Other\.venv\python.exe' $created) $false
Assert-Ownership 'lookalike path' (New-ProcessFixture 100 10 ($projectPython + '.other.exe') $created) $null $false
Assert-Ownership 'wrong child executable' (New-ProcessFixture 101 100 'C:\Other\python.exe' $created) $launcher $false
Assert-Ownership 'wrong parent PID' (New-ProcessFixture 101 999 $basePython ($created.AddSeconds(1))) $launcher $false
Assert-Ownership 'reused parent PID' $child (New-ProcessFixture 100 10 $projectPython ($created.AddMinutes(1))) $false
$withoutTime = New-ProcessFixture 100 10 $projectPython $created
$withoutTime.CreationDate = $null
Assert-Ownership 'missing creation date' $child $withoutTime $false
$notUvicorn = New-ProcessFixture 101 100 $basePython ($created.AddSeconds(1))
$notUvicorn.CommandLine = 'python.exe -c "print(''-m uvicorn backend_ai.main:app'')"'
Assert-Ownership 'embedded command text' $notUvicorn $launcher $false
$wrongModule = New-ProcessFixture 100 10 $projectPython $created
$wrongModule.CommandLine = 'python.exe -B -m uvicorn backend_ai.main:application'
Assert-Ownership 'different application' $wrongModule $null $false
Assert-Ownership 'unrelated parent invocation' $child $wrongModule $false
Write-Output '12 process ownership tests passed. No real processes were inspected or stopped.'
