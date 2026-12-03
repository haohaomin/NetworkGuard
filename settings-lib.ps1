$NGVersion='1.0.0-rc.1'
function Test-NGConfig($c) {
 if (-not $c -or $c.Mode -notin @('Monitor','SafeAuto')) {throw 'Invalid Mode'}
 $bounds=@{IntervalSec=@(15,300);FailThreshold=@(3,20);CooldownSec=@(60,3600);MinDnsFlushIntervalSec=@(900,86400);HistoryIntervalSec=@(60,3600)}
 foreach ($name in $bounds.Keys) {
  $p=$c.PSObject.Properties[$name]
  if (-not $p -or ($p.Value -isnot [int] -and $p.Value -isnot [long]) -or $p.Value -lt $bounds[$name][0] -or $p.Value -gt $bounds[$name][1]) {throw "Invalid $name"}
 }
 foreach ($name in @('AutoFlushDns','AllowDirectDiagnostics','AllowDirectFallback','AllowClashServiceStart','AllowClashServiceRestart','AllowApiDnsFlush','AllowTunRecovery','EnableHistory','EnableNotifications')) {
  $p=$c.PSObject.Properties[$name]
  if (-not $p -or $p.Value -isnot [bool]) {throw "Invalid $name"}
 }
 $allowed=@('https://www.microsoft.com/','https://www.baidu.com/','https://example.com/')
 $targets=@($c.Targets)
 if ($targets.Count -lt 2 -or $targets.Count -gt 3 -or @($targets | Select-Object -Unique).Count -ne $targets.Count) {throw 'Invalid probe targets'}
 foreach ($t in $targets) {if ($t -cnotin $allowed) {throw 'Unsupported probe URL'}}
 if ($c.AllowDirectFallback -and -not $c.AllowDirectDiagnostics) {throw 'Direct fallback requires direct diagnostics'}
 if ($c.AllowTunRecovery -and -not $c.AllowDirectDiagnostics) {throw 'TUN recovery requires direct diagnostics'}
 return $true
}
function Read-NGJson([string]$path) {
 if (Test-Path -LiteralPath $path -PathType Leaf) {return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json)}
 return $null
}
function Write-NGJson([string]$path,$value) {
 $tmp="$path.tmp"
 if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path).Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unsafe destination'}
 if (Test-Path -LiteralPath $tmp) {
  if ((Get-Item -LiteralPath $tmp).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe temporary file'}
  Remove-Item -LiteralPath $tmp -Force
 }
 $value | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $path -Force
}
