# Bounded local NDJSON history. No host names, IP addresses, URLs or credentials.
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
 [pscustomobject]@{SampleCount=$samples.Count;HealthySamples=$healthy;HealthySamplePercent=$percent;StateCounts=$groups;Transitions=@($records | Where-Object Type -eq 'Transition').Count;RecoveryEvents=@($records | Where-Object Type -eq 'Recovery').Count;RecentEvents=@($records | Where-Object Type -ne 'Sample' | Select-Object -Last 100)}
}
function Export-NGHistoryReport([string]$dir,[string]$output,[int]$days=30) {
 $r=@(Read-NGHistory $dir $days);$s=Get-NGHistorySummary $r
 $enc={param($x)[Net.WebUtility]::HtmlEncode([string]$x)}
 $pct='No samples';if ($null -ne $s.HealthySamplePercent) {$pct="$($s.HealthySamplePercent)%"}
 $counts=@($s.StateCounts | ForEach-Object {"<tr><td>$(& $enc $_.State)</td><td>$($_.Count)</td></tr>"}) -join ''
 $events=@($s.RecentEvents | Sort-Object Time -Descending | ForEach-Object {"<tr><td>$(& $enc $_.Time)</td><td>$(& $enc $_.Type)</td><td>$(& $enc $_.Code)</td></tr>"}) -join ''
 $html=@"
<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>NetworkGuard local report</title><style>body{font:15px system-ui,sans-serif;background:#f3f5f7;color:#16212b;max-width:940px;margin:42px auto;padding:0 18px}h1,h2{margin-top:28px}.metrics{display:flex;gap:12px;flex-wrap:wrap}.tile{flex:1;background:white;border:1px solid #d8e0e8;padding:16px;border-radius:8px;min-width:120px}.tile strong{display:block;font-size:26px;margin-top:8px}table{width:100%;border-collapse:collapse;background:white}td,th{text-align:left;padding:10px;border-bottom:1px solid #d8e0e8}small,p{color:#52616e}</style><h1>NetworkGuard local report</h1><p>Last $days days of retained samples. UTC timestamps. Sampling percentage is not time-weighted uptime.</p><div class="metrics"><div class="tile">Samples<strong>$($s.SampleCount)</strong></div><div class="tile">Healthy samples<strong>$pct</strong></div><div class="tile">Transitions<strong>$($s.Transitions)</strong></div><div class="tile">Recovery events<strong>$($s.RecoveryEvents)</strong></div></div><h2>State distribution</h2><table><tr><th>State</th><th>Samples</th></tr>$counts</table><h2>Recent fault / recovery timeline</h2><table><tr><th>UTC time</th><th>Type</th><th>Code</th></tr>$events</table><p>Generated locally; no network addresses, credentials, or raw diagnostic payloads are included.</p></html>
"@
 $html | Set-Content -LiteralPath $output -Encoding UTF8
 return $s
}
