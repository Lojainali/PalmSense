# Pure ownership checks: no process is read or stopped by this file.
function Test-PalmSenseAIInvocation {
    param($ProcessInfo)
    if ($null -eq $ProcessInfo) { return $false }
    # Match arguments at their real positions, not text embedded in another command.
    return ([string]$ProcessInfo.CommandLine -match '^\s*(?:"[^"]+"|\S+)\s+(?:-B\s+)?-m\s+uvicorn\s+backend_ai\.main:app(?:\s|$)')
}

function Test-PalmSenseAIProcess {
    param(
        $Listener,
        $ParentProcess,
        [string]$ProjectPythonPath,
        [string]$BasePythonPath
    )
    if (-not (Test-PalmSenseAIInvocation $Listener)) { return $false }
    $listenerPath = ([string]$Listener.ExecutablePath).Replace('/', '\')
    $projectPath = $ProjectPythonPath.Replace('/', '\')
    if ($listenerPath -ieq $projectPath) { return $true }

    # On Windows, venv's python.exe can launch the base interpreter as its child.
    # The child's executable alone never proves that it belongs to this project.
    if ([string]::IsNullOrWhiteSpace($BasePythonPath) -or
        $listenerPath -ine $BasePythonPath.Replace('/', '\') -or
        -not (Test-PalmSenseAIInvocation $ParentProcess)) { return $false }
    $parentPath = ([string]$ParentProcess.ExecutablePath).Replace('/', '\')
    if ($parentPath -ine $projectPath -or
        $Listener.ParentProcessId -ne $ParentProcess.ProcessId) { return $false }
    # A reused parent PID can identify a process started after the listener.
    if ($ParentProcess.CreationDate -isnot [datetime] -or
        $Listener.CreationDate -isnot [datetime] -or
        $ParentProcess.CreationDate -gt $Listener.CreationDate) { return $false }
    return $true
}
