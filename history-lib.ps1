# Bounded local NDJSON history. No host names, IP addresses, URLs or credentials.
. (Join-Path $PSScriptRoot 'localization.ps1')
function Write-NGHistory([string]$dir,[string]$type,[string]$code) {
 if ($type -notin @('Sample','Transition','Recovery') -or $code -notmatch '^[A-Z0-9_]{1,64}$') {return}
 $path=Join-Path $dir 'history.ndjson'
 try {
  if ((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -ge 2MB) {
   for ($i=2;$i -ge 1;$i--) {
    $src="$path.$i";$dest="$path."+($i+1)
    if (Test-Path -LiteralPath $src) {Move-Item -LiteralPath $src -Destination $dest -Force}
   }
   Move-Item -LiteralPath $path -Destination "$path.1" -Force
  }
  [ordered]@{Time=[datetime]::UtcNow.ToString('o');Type=$type;Code=$code} | ConvertTo-Json -Compress | Add-Content -LiteralPath $path -Encoding UTF8
 } catch {# History errors must not stop network monitoring.
 }
}
function Read-NGHistory([string]$dir,[int]$days=30) {
 $cutoff=[datetime]::UtcNow.AddDays(-$days)
 $path=Join-Path $dir 'history.ndjson'
 foreach ($p in @("$path.3","$path.2","$path.1",$path)) {
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {continue}
  if ((Get-Item -LiteralPath $p).Length -gt 3MB) {continue}
  foreach ($line in [IO.File]::ReadLines($p)) {
   try {
    $r=$line | ConvertFrom-Json
    if ($r.Type -notin @('Sample','Transition','Recovery') -or $r.Code -notmatch '^[A-Z0-9_]{1,64}$') {continue}
    $t=[datetimeoffset]::Parse([string]$r.Time).UtcDateTime
    if ($t -ge $cutoff -and $t -le [datetime]::UtcNow.AddMinutes(5)) {[pscustomobject]@{Time=$t.ToString('o');Type=$r.Type;Code=$r.Code}}
   } catch {}
  }
 }
}
function Get-NGHistorySummary($records) {
 $samples=@($records | Where-Object Type -eq 'Sample')
 $healthy=@($samples | Where-Object Code -like 'HEALTHY_*').Count
 $percent=$null
 if ($samples.Count -gt 0) {$percent=[math]::Round(100*$healthy/$samples.Count,2)}
 $groups=@($samples | Group-Object Code | Sort-Object Count -Descending | ForEach-Object {[pscustomobject]@{State=$_.Name;Count=$_.Count}})
 $daily=@($samples | Group-Object {([datetimeoffset]::Parse([string]$_.Time)).UtcDateTime.ToString('yyyy-MM-dd')} | Sort-Object Name | ForEach-Object {
  $good=@($_.Group | Where-Object Code -like 'HEALTHY_*').Count
  [pscustomobject]@{Date=$_.Name;Samples=$_.Count;HealthySamples=$good;HealthySamplePercent=[math]::Round(100*$good/$_.Count,2)}
 })
 [pscustomobject]@{SampleCount=$samples.Count;HealthySamples=$healthy;HealthySamplePercent=$percent;StateCounts=$groups;Daily=$daily;Transitions=@($records | Where-Object Type -eq 'Transition').Count;RecoveryEvents=@($records | Where-Object Type -eq 'Recovery').Count;RecentEvents=@($records | Where-Object Type -ne 'Sample' | Select-Object -Last 100)}
}
function Export-NGHistoryReport([string]$dir,[string]$output,[int]$days=30,[string]$language='auto') {
 Set-NGLanguage $language
 $r=@(Read-NGHistory $dir $days);$s=Get-NGHistorySummary $r
 $enc={param($x)[Net.WebUtility]::HtmlEncode([string]$x)}
 $pct=Get-NGText ReportEmpty;if ($null -ne $s.HealthySamplePercent) {$pct="$($s.HealthySamplePercent)%"}
 $empty="<tr><td colspan='3'>$(& $enc (Get-NGText ReportEmpty))</td></tr>"
 $counts=@($s.StateCounts | ForEach-Object {"<tr><td>$(& $enc (Get-NGStateLabel $_.State))<small>$(& $enc $_.State)</small></td><td>$($_.Count)</td></tr>"}) -join ''
 $events=@($s.RecentEvents | Sort-Object Time -Descending | ForEach-Object {"<tr><td>$(& $enc $_.Time)</td><td>$(& $enc (Get-NGText ('Type_'+$_.Type)))</td><td>$(& $enc (Get-NGStateLabel $_.Code))<small>$(& $enc $_.Code)</small></td></tr>"}) -join ''
 $trend=@($s.Daily | ForEach-Object {
  $width=([double]$_.HealthySamplePercent).ToString('0.##',[Globalization.CultureInfo]::InvariantCulture)
  "<tr><td>$(& $enc $_.Date)</td><td>$($_.Samples)</td><td><div class='bar' role='img' aria-label='$width%'><div style='width:$width%'></div></div><span class='ratio'>$width%</span></td></tr>"
 }) -join ''
 if(-not $counts){$counts=$empty};if(-not $events){$events=$empty};if(-not $trend){$trend=$empty}
 $title=& $enc (Get-NGText ReportTitle);$period=& $enc ((Get-NGText ReportPeriod) -f $days);$locale=Get-NGLanguage
 $html=@"
<!doctype html><html lang="$locale"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>NetworkGuard · $title</title>
<style>*{box-sizing:border-box}body{font:15px/1.55 system-ui,"Microsoft YaHei UI",sans-serif;background:#f0f4f8;color:#172b41;max-width:1100px;margin:36px auto;padding:0 18px}header{background:#173a5c;color:#fff;border-radius:14px;padding:24px 28px}header p{margin:0;color:#cbddeb}h1{font-size:30px;margin:3px 0 6px}h2{font-size:18px;margin:0 0 14px}.metrics{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:12px;margin:16px 0}.tile,section{background:white;border:1px solid #d7e2eb;border-radius:12px;padding:18px}.tile span{color:#52677d;font-size:13px}.tile strong{display:block;font-size:26px;margin-top:8px;color:#1a609e;font-variant-numeric:tabular-nums}section{margin-top:14px;overflow:auto}table{width:100%;border-collapse:collapse}td,th{text-align:left;padding:11px 8px;border-bottom:1px solid #e2e9f0}th{font-size:13px;color:#52677d;background:#f4f7fa}td small{display:block;color:#718297;font-size:11px}.bar{height:9px;width:65%;display:inline-block;background:#e0e8ee;border-radius:6px;overflow:hidden;vertical-align:middle}.bar div{height:100%;background:#137a53}.ratio{display:inline-block;margin-left:10px;font-variant-numeric:tabular-nums}footer{font-size:13px;color:#52677d;margin:20px 0}@media(max-width:700px){.metrics{grid-template-columns:repeat(2,minmax(0,1fr))}.bar{width:48%}header{padding:16px}h1{font-size:24px}}</style></head>
<body><header><p>NETWORKGUARD / LOCAL REPORT</p><h1>$title</h1><p>$period</p></header>
<div class="metrics"><div class="tile"><span>$(& $enc (Get-NGText ReportSamples))</span><strong>$($s.SampleCount)</strong></div><div class="tile"><span>$(& $enc (Get-NGText ReportHealthy))</span><strong>$pct</strong></div><div class="tile"><span>$(& $enc (Get-NGText ReportTransitions))</span><strong>$($s.Transitions)</strong></div><div class="tile"><span>$(& $enc (Get-NGText ReportRecoveries))</span><strong>$($s.RecoveryEvents)</strong></div></div>
<section><h2>$(& $enc (Get-NGText ReportTrend))</h2><table><tr><th>$(& $enc (Get-NGText ReportDay))</th><th>$(& $enc (Get-NGText ReportCount))</th><th>$(& $enc (Get-NGText ReportRatio))</th></tr>$trend</table></section>
<section><h2>$(& $enc (Get-NGText ReportDistribution))</h2><table><tr><th>$(& $enc (Get-NGText Network))</th><th>$(& $enc (Get-NGText ReportCount))</th></tr>$counts</table></section>
<section><h2>$(& $enc (Get-NGText ReportTimeline))</h2><table><tr><th>$(& $enc (Get-NGText ReportTime))</th><th>$(& $enc (Get-NGText ReportType))</th><th>$(& $enc (Get-NGText ReportCode))</th></tr>$events</table></section><footer>$(& $enc (Get-NGText ReportFooter))</footer></body></html>
"@
 $html | Set-Content -LiteralPath $output -Encoding UTF8
 return $s
}
