[CmdletBinding()]
param([ValidateRange(1,90)][int]$Days=30,[string]$OutputPath,[switch]$Json,[switch]$Open,[ValidateSet('auto','zh-CN','en-US')][string]$Language)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'history-lib.ps1')
. (Join-Path $PSScriptRoot 'preferences-lib.ps1')
if(-not $Language){
 $config=Join-Path $PSScriptRoot 'config.json';$Language='auto'
 if(Test-Path -LiteralPath $config){try{$c=Get-Content -LiteralPath $config -Raw -Encoding UTF8|ConvertFrom-Json;if($c.Language -in @('auto','zh-CN','en-US')){$Language=$c.Language}}catch{}}
 $Language=Read-NGPreference Language $Language
}
if ($Json) {Get-NGHistorySummary @(Read-NGHistory $PSScriptRoot $Days) | ConvertTo-Json -Depth 8;return}
if (-not $OutputPath) {
 $dir=Join-Path $env:LOCALAPPDATA 'NetworkGuard\Reports'
 New-Item -ItemType Directory -Path $dir -Force | Out-Null
 $OutputPath=Join-Path $dir ('report-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.html')
}
[void](Export-NGHistoryReport $PSScriptRoot $OutputPath $Days $Language)
$resolved=(Get-Item -LiteralPath $OutputPath).FullName
if ($Open) {Start-Process $resolved}
$resolved
