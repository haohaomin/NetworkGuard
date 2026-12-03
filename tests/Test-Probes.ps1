$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'settings-lib.ps1')
. (Join-Path $root 'probe-lib.ps1')
. (Join-Path $root 'history-lib.ps1')
function Assert-NG($value,[string]$message){if(-not $value){throw $message}}
$google=Get-NGGoogleUrl
Assert-NG ((Get-NGProbeResult $google 0 '204' 400 7890).Success) 'Google 204 rejected'
Assert-NG (-not (Get-NGProbeResult $google 0 '200' 400 7890).Success) 'Google 200 accepted'
Assert-NG (-not (Get-NGProbeResult $google 0 '302' 400 7890).Success) 'Google redirect accepted'
Assert-NG ((Get-NGProbeResult $google 35 '000' 300 7890).Failure -eq 'Tls') 'TLS error classification failed'
Assert-NG ((Get-NGProbeResult $google 28 '000' 5000 0).Failure -eq 'Timeout') 'Timeout classification failed'
Assert-NG ((Get-NGProbeResult 'https://example.com/' 0 '200' 100 0).Success) 'Ordinary 200 rejected'
Assert-NG (-not (Get-NGProbeResult 'https://example.com/' 0 '302' 100 0).Success) 'Ordinary redirect accepted'
Assert-NG ((ConvertTo-NGProbeStatus $null) -eq 'NotTested' -and (ConvertTo-NGProbeStatus $true) -eq 'Pass' -and (ConvertTo-NGProbeStatus $false) -eq 'Fail') 'Probe tri-state failed'
'PASS: HTTPS/Google status, TLS, timeout and tri-state cases'
# Replacing the probe in this test scope makes cache behavior deterministic.
$script:MockCalls=0
function Invoke-NGProbe([string]$url,[int]$port=0){
 $script:MockCalls++
 Get-NGProbeResult $url 0 '204' 42 $port
}
$a=Get-NGGoogleObservation 7890 60
$b=Get-NGGoogleObservation 7890 60
Assert-NG ($script:MockCalls -eq 1 -and $a.CheckedAt -eq $b.CheckedAt) 'Healthy cache was not reused'
$c=Get-NGGoogleObservation 7890 60 $true
Assert-NG ($script:MockCalls -eq 2) 'Forced fresh check was cached'
$d=Get-NGGoogleObservation 0 60
Assert-NG ($script:MockCalls -eq 3 -and $d.Route -eq 'Ordinary') 'Changed path reused stale cache'
'PASS: Google cache, forced fresh check and route isolation'
$template=Read-NGJson (Join-Path $root 'config.example.json')
$prior=[pscustomobject]@{Mode='SafeAuto';Targets=@('https://www.microsoft.com/','https://www.baidu.com/','https://example.com/');AllowDirectDiagnostics=$true}
$cfg=Merge-NGConfig $template $prior
Assert-NG ((Test-NGConfig $cfg) -and $cfg.Mode -eq 'SafeAuto' -and $cfg.AllowDirectDiagnostics -and $cfg.Language -eq 'auto' -and $cfg.EnableGoogleCheck -and $cfg.Targets.Count -eq 2 -and 'https://www.microsoft.com/' -notin $cfg.Targets) 'Default migration failed'
$template=Read-NGJson (Join-Path $root 'config.example.json')
$prior=[pscustomobject]@{Targets=@('https://www.microsoft.com/','https://example.com/');Language='en-US'}
$cfg=Merge-NGConfig $template $prior
Assert-NG ((Test-NGConfig $cfg) -and $cfg.Language -eq 'en-US' -and 'https://www.microsoft.com/' -in $cfg.Targets) 'Custom targets should be preserved'
'PASS: default target migration and custom user settings'
$dir=Join-Path ([IO.Path]::GetTempPath()) ('NG-localization-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir|Out-Null
try{
 Write-NGHistory $dir 'Sample' 'HEALTHY_PROXY'
 Write-NGHistory $dir 'Sample' 'PROXY_PATH_FAULT'
 Write-NGHistory $dir 'Recovery' 'RECOVERY_DNS'
 $summary=Get-NGHistorySummary @(Read-NGHistory $dir 30)
 Assert-NG ($summary.SampleCount -eq 2 -and $summary.HealthySamplePercent -eq 50 -and $summary.Daily.Count -eq 1 -and $summary.Daily[0].HealthySamplePercent -eq 50) 'Daily trend aggregation failed'
 foreach($language in @('zh-CN','en-US')){
  $out=Join-Path $dir "$language.html"
  [void](Export-NGHistoryReport $dir $out 30 $language)
  $html=Get-Content -LiteralPath $out -Raw -Encoding UTF8
  Assert-NG ($html.Contains("lang=""$language""") -and $html.Contains((Get-NGText ReportTitle)) -and $html.Contains('50%') -and $html.Contains('RECOVERY_DNS')) "Report locale $language failed"
 }
 'PASS: daily trend and both localized HTML reports'
}finally{Remove-Item -LiteralPath $dir -Recurse -Force}
