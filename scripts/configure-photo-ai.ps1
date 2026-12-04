param(
    [ValidateSet('gemini', 'groq')][string]$Provider = 'gemini',
    [switch]$FromClipboard,
    [switch]$Help,
    [switch]$SkipRestart
)
$ErrorActionPreference = 'Stop'
if ($Help) {
    Write-Host 'Saves a key locally, selects its provider, then restarts this project AI service.'
    Write-Host 'Use a Free plan account with billing disabled. This script never creates a subscription.'
    Write-Host 'Usage: powershell -NoProfile -ExecutionPolicy Bypass -File scripts/configure-photo-ai.ps1 -Provider groq -FromClipboard'
    Write-Host 'With -FromClipboard, wait for the prompt, copy only the API key, then press Enter.'
    return
}
$projectDir = Split-Path -Parent $PSScriptRoot
$runtimeDir = Join-Path $projectDir '.runtime'
$keyPath = Join-Path $runtimeDir "$Provider-api-key.txt"
$providerPath = Join-Path $runtimeDir 'photo-ai-provider.txt'
$keyPage = if ($Provider -eq 'groq') { 'https://console.groq.com/keys' } else { 'https://aistudio.google.com/api-keys' }
Write-Host "Use a Free plan account from $keyPage without enabling billing."
Write-Host 'This script never enables billing. The API service enforces your project quota.'
$pointer = [IntPtr]::Zero
$secureKey = $null
try {
    if ($FromClipboard) {
        # Prompt after the command has started: copying the command itself must
        # not replace the key immediately before the clipboard is read.
        Read-Host "Copy ONLY the full $Provider API key now, then return here and press Enter (do not paste)" | Out-Null
        $plainKey = Get-Clipboard -Raw
        if ($null -eq $plainKey) { $plainKey = '' }
        $plainKey = $plainKey.Trim()
    } else {
        Write-Host 'Paste the full key using right-click, then press Enter. It stays hidden. Do not send it in chat.'
        $secureKey = Read-Host "$Provider API key" -AsSecureString
        $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
        $plainKey = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer).Trim()
    }
    if ($plainKey -notmatch '^[\x21-\x7E]{20,512}$') {
        throw 'The key is incomplete or contains spaces/hidden characters. Copy only the full key, then run this script with -FromClipboard.'
    }
    New-Item -ItemType Directory -Path $runtimeDir -Force | Out-Null
    Set-Content -LiteralPath $keyPath -Value $plainKey -Encoding UTF8
    Set-Content -LiteralPath $providerPath -Value $Provider -Encoding UTF8
} finally {
    if ($pointer -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
    $plainKey = $null
    if ($null -ne $secureKey) { $secureKey.Dispose() }
}
Write-Host 'Key saved locally in the ignored .runtime folder. It is not included in the Android app.'
Write-Host "Selected photo explanation service: $Provider. Access will be checked on the next scan."
if (-not $SkipRestart) {
    & (Join-Path $PSScriptRoot 'start-local-ai.ps1') -SkipDevice -RestartAI
}
