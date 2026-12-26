#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$DataDir,
    [switch]$DebugBuild,
    [switch]$Offline
)

$ErrorActionPreference = 'Stop'
if ($DataDir) {
    $DataDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DataDir)
}
Push-Location -LiteralPath $PSScriptRoot
try {
    $options = @('run', '--locked', '-p', 'playbook')
    if (-not $DebugBuild) { $options += '--release' }
    if ($Offline) { $options += '--offline' }
    if ($DataDir) { $options += @('--', '--data-dir', $DataDir) }
    & cargo @options
    if ($LASTEXITCODE -ne 0) { throw "Playbook exited with code $LASTEXITCODE" }
} finally {
    Pop-Location
}
