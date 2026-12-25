[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath
)

$ErrorActionPreference = "Stop"
Write-Host "The synthetic T-impact sound patch is disabled. Existing sound code, assets, and animation timing are preserved."
