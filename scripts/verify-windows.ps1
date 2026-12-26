#Requires -Version 5.1
# Run on Windows x64 with the MSVC toolchain and Windows SDK.
[CmdletBinding()]
param(
    [switch]$Offline,
    [switch]$Replay,
    [switch]$Solid,
    [int]$Jobs = 0
)
$ErrorActionPreference = 'Stop'
$previousOffline = $env:CARGO_NET_OFFLINE
$previousComposition = $env:GPUI_DISABLE_DIRECT_COMPOSITION
$previousJobs = $env:CARGO_BUILD_JOBS
function Invoke-PlaybookCargo {
    & cargo @args
    if ($LASTEXITCODE -ne 0) { throw "cargo $args exited with code $LASTEXITCODE" }
}

Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    if ($Offline) { $env:CARGO_NET_OFFLINE = 'true' }
    if ($Jobs -gt 0) { $env:CARGO_BUILD_JOBS = $Jobs.ToString() }
    Invoke-PlaybookCargo fmt --all '--' --check
    Invoke-PlaybookCargo clippy --locked --workspace --all-targets --all-features '--' -D warnings
    Invoke-PlaybookCargo test --locked --workspace --all-targets --all-features
    Invoke-PlaybookCargo test --locked --workspace
    Invoke-PlaybookCargo run --locked -p playbook '--' --self-test

    if ($Replay -or $Solid) {
        Invoke-PlaybookCargo build --locked -p playbook --features capture
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
        if ($Replay) {
            $env:GPUI_DISABLE_DIRECT_COMPOSITION = $null
            Invoke-PlaybookCargo run --locked -p playbook --features capture '--' --verify "build/verify-$stamp"
        }
        if ($Solid) {
            $env:GPUI_DISABLE_DIRECT_COMPOSITION = '1'
            Invoke-PlaybookCargo run --locked -p playbook --features capture '--' --verify "build/verify-$stamp-solid"
        }
    }
} finally {
    $env:CARGO_NET_OFFLINE = $previousOffline
    $env:CARGO_BUILD_JOBS = $previousJobs
    $env:GPUI_DISABLE_DIRECT_COMPOSITION = $previousComposition
    Pop-Location
}
