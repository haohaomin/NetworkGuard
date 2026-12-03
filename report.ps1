[CmdletBinding()]
param([ValidateRange(1,90)][int]$Days=30,[string]$OutputPath,[switch]$Json,[switch]$Open)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'history-lib.ps1')
if ($Json) {Get-NGHistorySummary @(Read-NGHistory $PSScriptRoot $Days) | ConvertTo-Json -Depth 8;return}
if (-not $OutputPath) {
 $dir=Join-Path $env:LOCALAPPDATA 'NetworkGuard\Reports'
 New-Item -ItemType Directory -Path $dir -Force | Out-Null
 $OutputPath=Join-Path $dir ('report-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.html')
}
[void](Export-NGHistoryReport $PSScriptRoot $OutputPath $Days)
$resolved=(Get-Item -LiteralPath $OutputPath).FullName
if ($Open) {Start-Process $resolved}
$resolved
