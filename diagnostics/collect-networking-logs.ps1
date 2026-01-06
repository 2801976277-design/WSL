#Requires -RunAsAdministrator

# DEPRECATED: This script is now a wrapper for collect-wsl-logs.ps1 -LogProfile networking
# Please use: .\collect-wsl-logs.ps1 -LogProfile networking [-RestartWslReproMode]

[CmdletBinding()]
Param (
    [switch]$RestartWslReproMode = $false
)

Write-Host -ForegroundColor Yellow "NOTE: This script is deprecated. Please use: .\collect-wsl-logs.ps1 -LogProfile networking"
Write-Host -ForegroundColor Yellow "Forwarding to collect-wsl-logs.ps1 -LogProfile networking..."
Write-Host ""

$scriptPath = Join-Path $PSScriptRoot "collect-wsl-logs.ps1"

if ($RestartWslReproMode)
{
    & $scriptPath -LogProfile networking -RestartWslReproMode
}
else
{
    & $scriptPath -LogProfile networking
}
