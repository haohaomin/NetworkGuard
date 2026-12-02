[CmdletBinding()]
param([ValidateSet('Monitor','SafeAuto')][string]$Mode,[switch]$Once,[switch]$SelfTest,[switch]$Diagnose)
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
$log=Join-Path $root 'guard.log'
$status=Join-Path $root 'status.json'
$state=Join-Path $root 'recovery-state.json'
$serviceState=Join-Path $root 'service-state.json'
$backup=Join-Path $root 'proxy-fallback.json'
$key='HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$clash=Join-Path $env:APPDATA 'io.github.clash-verge-rev.clash-verge-rev'
function Field($o,[string]$n,$default=$null) {
 if ($null -ne $o -and $null -ne $o.PSObject.Properties[$n]) { return $o.PSObject.Properties[$n].Value }; return $default
}
function Save-Json($path,$o) {
 $tmp="$path.tmp"; $o | ConvertTo-Json -Depth 7 | Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $path -Force
}
function Load-Json($path) {
 if (Test-Path -LiteralPath $path) { return (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json) }; return $null
}
function Log([string]$s) {
 if ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -ge 2MB) { Move-Item -LiteralPath $log -Destination "$log.1" -Force }
 ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$s) | Add-Content -LiteralPath $log -Encoding UTF8
}
function Flag($name) {
 $path=Join-Path $clash 'verge.yaml'; if (-not (Test-Path -LiteralPath $path)) { return $null }
 $m=Select-String -LiteralPath $path -Pattern ('^\s*'+[regex]::Escape($name)+'\s*:\s*(true|false)\s*(?:#.*)?$') | Select-Object -First 1
 if ($m) { return ($m.Matches[0].Groups[1].Value -eq 'true') }; return $null
}
function Proxy-State {
 $p=Get-ItemProperty -LiteralPath $key
 $server=[string](Field $p 'ProxyServer' ''); $pac=[string](Field $p 'AutoConfigURL' ''); $endpoint=$server; $port=0
 if ($server -match '(?:^|;)https=([^;]+)') { $endpoint=$Matches[1] } elseif ($server -match '(?:^|;)http=([^;]+)') { $endpoint=$Matches[1] }
 if ($endpoint -match '^(?:http://)?(?:127\.0\.0\.1|localhost):([0-9]{1,5})$') { $n=[int]$Matches[1]; if ($n -ge 1 -and $n -le 65535) { $port=$n } }
 [pscustomobject]@{Enabled=([int](Field $p 'ProxyEnable' 0) -eq 1);Server=$server;Pac=$pac;Port=$port;Guard=(Flag 'enable_proxy_guard');Tun=(Flag 'enable_tun_mode');ClashProxy=(Flag 'enable_system_proxy')}
}
function Physical-State {
 $up=@(Get-NetAdapter -Physical | Where-Object Status -eq 'Up'); $names=@($up | ForEach-Object Name)
 if ($up.Count -eq 0) { return [pscustomobject]@{Kind='NO_PHYSICAL_LINK';Names=$names;Gateway=$null} }
 foreach ($nic in $up) {
  $ip=Get-NetIPConfiguration -InterfaceIndex $nic.ifIndex
  $v4=@($ip.IPv4Address | Where-Object { $_ -and $_.IPAddress -and $_.IPAddress -notmatch '^(169\.254\.|0\.|127\.)' })
  $v6=@($ip.IPv6Address | Where-Object { $_ -and $_.IPAddress -and $_.IPAddress -notmatch '^(fe80:|::)' })
  $g4=@($ip.IPv4DefaultGateway | Where-Object { $_ -and $_.NextHop -and $_.NextHop -ne '0.0.0.0' })
  $g6=@($ip.IPv6DefaultGateway | Where-Object { $_ -and $_.NextHop -and $_.NextHop -ne '::' })
  if (($v4.Count -gt 0 -and $g4.Count -gt 0) -or ($v6.Count -gt 0 -and $g6.Count -gt 0)) {
   $gw=$null; if ($g4.Count -gt 0) { $gw=$g4[0].NextHop }; return [pscustomobject]@{Kind='READY';Names=$names;Gateway=$gw}
  }
 }
 [pscustomobject]@{Kind='LINK_NO_ROUTE';Names=$names;Gateway=$null}
}
function Test-Port([int]$port) {
 $c=New-Object Net.Sockets.TcpClient; $ar=$null
 try { $ar=$c.BeginConnect('127.0.0.1',$port,$null,$null); if (-not $ar.AsyncWaitHandle.WaitOne(1200)) { return $false }; $c.EndConnect($ar); return $c.Connected }
 catch { return $false } finally { if ($ar) { $ar.AsyncWaitHandle.Close() }; $c.Close() }
}
function Test-Https([int]$port=0) {
 foreach ($url in $cfg.Targets) {
  $a=@('--disable','--silent','--connect-timeout','3','--max-time','5','--output','NUL','--write-out','%{http_code}')
  if ($port -gt 0) { $a+=@('--proxy',"http://127.0.0.1:$port",'--noproxy','never-match.invalid') } else { $a+=@('--noproxy','*') }
  $a+=$url
  try { $code=& "$env:SystemRoot\System32\curl.exe" @a; if ($LASTEXITCODE -eq 0 -and [string]$code -match '^[23][0-9]{2}$') { return $true } } catch {}
 }; return $false
}
function Test-Dns {
 foreach ($n in @('www.microsoft.com','www.baidu.com','example.com')) {
  try { if (@(Resolve-DnsName -Name $n -Type A -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object { Field $_ 'IPAddress' $null }).Count -gt 0) { return $true } } catch {}
 }; return $false
}
function Test-Gateway($gw) {
 if (-not $gw) { return $null }; $p=New-Object Net.NetworkInformation.Ping
 try { return ($p.Send([string]$gw,1000).Status -eq 'Success') } catch { return $false } finally { $p.Dispose() }
}
function Classify($physical,$supported,$enabled,$proxy,$direct,$dns) {
 if ($physical -ne 'READY') { return $physical }
 if (-not $supported) { return 'PROXY_UNVERIFIED' }
 if ($enabled -and $proxy -eq $true) { return 'HEALTHY_PROXY' }
 if (-not $enabled -and $direct -eq $true) { return 'HEALTHY_ROUTE' }
 if ($enabled -and $direct -eq $true) { return 'PROXY_PATH_FAULT' }
 if ($enabled -and $null -eq $direct) { return 'PROXY_FAULT_UNCONFIRMED' }
 if ($direct -eq $false -and $dns -eq $false) { return 'DNS_SUSPECTED' }
 return 'UPSTREAM_OR_ROUTE_FAULT'
}
function Health {
 $link=Physical-State; $p=Proxy-State
 $supported=((-not $p.Pac) -and ((-not $p.Enabled) -or $p.Port -gt 0))
 $portOk=$null;$proxyOk=$null;$directOk=$null;$dnsOk=$null;$gwOk=$null
 if ($link.Kind -eq 'READY' -and $supported) {
  if ($p.Enabled) {
   $portOk=Test-Port $p.Port; $proxyOk=$false
   if ($portOk) { $proxyOk=Test-Https $p.Port }
   if (-not $proxyOk -and $cfg.AllowDirectDiagnostics) { $directOk=Test-Https }
  } else { $directOk=Test-Https }
  if ($proxyOk -ne $true -and $directOk -ne $true) { $dnsOk=Test-Dns; $gwOk=Test-Gateway $link.Gateway }
 }
 $kind=Classify $link.Kind $supported $p.Enabled $proxyOk $directOk $dnsOk
 [pscustomobject]@{Version='0.2.0';Time=(Get-Date).ToString('o');State=$kind;Mode=$runMode;PhysicalAdapters=$link.Names;GatewayPing=$gwOk;ProxyEnabled=$p.Enabled;ProxyPort=$p.Port;ProxyGuard=$p.Guard;TunConfigured=$p.Tun;LocalProxyPort=$portOk;ProxyHttps=$proxyOk;DirectRouteHttps=$directOk;Dns=$dnsOk}
}
function Refresh-Proxy {
 if (-not ('NetworkGuard.WinInet' -as [type])) {
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace NetworkGuard {
 public static class WinInet {
  [DllImport("wininet.dll", SetLastError=true)]
  public static extern bool InternetSetOption(IntPtr h, int o, IntPtr b, int len);
 }
}
'@
 }
 [void][NetworkGuard.WinInet]::InternetSetOption([IntPtr]::Zero,39,[IntPtr]::Zero,0)
 [void][NetworkGuard.WinInet]::InternetSetOption([IntPtr]::Zero,37,[IntPtr]::Zero,0)
}
function Can-Fallback($p) {
 if ($p.Guard -ne $false -or $p.Tun -ne $false -or $p.ClashProxy -ne $true -or $p.Pac -or $p.Port -le 0 -or $p.Server -notmatch '^(?:127\.0\.0\.1|localhost):[0-9]{1,5}$') { return $false }
 $path=Join-Path $clash 'config.yaml'; if (-not (Test-Path -LiteralPath $path)) { return $false }
 $m=Select-String -LiteralPath $path -Pattern '^\s*mixed-port\s*:\s*([0-9]+)\s*(?:#.*)?$' | Select-Object -First 1
 if (-not $m -or [int]$m.Matches[0].Groups[1].Value -ne $p.Port) { return $false }
 $virtual=@(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ($_.Name+' '+$_.InterfaceDescription) -match 'Wintun|Mihomo|Clash|WireGuard|Tailscale|TAP-Windows|OpenVPN' })
 return ($virtual.Count -eq 0)
}
function Start-Fallback {
 if (-not $cfg.AllowDirectFallback -or -not $cfg.AllowDirectDiagnostics -or (Test-Path -LiteralPath $backup)) { return }
 $p=Proxy-State
 if (-not $p.Enabled -or -not (Can-Fallback $p)) { Log 'FALLBACK_SKIPPED: guard/TUN/config conditions not satisfied';return }
 if (-not (Test-Https)) { return }; if ((Test-Port $p.Port) -and (Test-Https $p.Port)) { return }
 Save-Json $backup ([ordered]@{Time=(Get-Date).ToString('o');ProxyServer=$p.Server;ProxyEnable=1;Port=$p.Port})
 Set-ItemProperty -LiteralPath $key -Name ProxyEnable -Value 0; Refresh-Proxy; Log 'PROXY_FALLBACK: system proxy disabled; backup saved'
}
function Restore-Fallback {
 if (-not (Test-Path -LiteralPath $backup)) { $script:restoreCount=0;return }
 $b=Load-Json $backup; $p=Proxy-State
 if ($p.Server -ne $b.ProxyServer -or $p.Pac -or $p.Enabled) {
  Move-Item -LiteralPath $backup -Destination "$backup.closed" -Force; $script:restoreCount=0; Log 'FALLBACK_CLOSED: settings changed or proxy already enabled';return
 }
 if (-not (Can-Fallback $p)) { $script:restoreCount=0;return }
 if ((Test-Port $p.Port) -and (Test-Https $p.Port)) { $script:restoreCount++ } else { $script:restoreCount=0 }
 if ($script:restoreCount -ge $cfg.FailThreshold) {
  Set-ItemProperty -LiteralPath $key -Name ProxyEnable -Value 1; Refresh-Proxy
  Move-Item -LiteralPath $backup -Destination "$backup.closed" -Force; $script:restoreCount=0; Log 'PROXY_RESTORED: repeated successful proxy tests'
 }
}
function Clash-State {
 $svc=Get-Service -Name 'clash_verge_service' -ErrorAction SilentlyContinue
 $session=(Get-Process -Id $PID).SessionId
 $gui=@(Get-Process -Name 'clash-verge' -ErrorAction SilentlyContinue | Where-Object SessionId -eq $session)
 $core=@(Get-Process -Name 'verge-mihomo','mihomo' -ErrorAction SilentlyContinue)
 $s='Missing';if ($svc) {$s=[string]$svc.Status}
 [pscustomobject]@{GuiRunning=($gui.Count -gt 0);CoreRunning=($core.Count -gt 0);ServiceStatus=$s}
}
function Service-Decision($kind,$enabled,$portOk,$gui,$core,$svc,$allowStart,$allowRestart) {
 if ($kind -in @('NO_PHYSICAL_LINK','LINK_NO_ROUTE','PROXY_UNVERIFIED','CHECK_ERROR') -or $kind -like 'HEALTHY_*' -or -not $enabled -or $portOk -ne $false -or -not $gui -or $core) {return 'None'}
 if ($svc -eq 'Stopped' -and $allowStart) {return 'Start'}
 if ($svc -eq 'Running' -and $allowRestart) {return 'Restart'}
 return 'None'
}
function Test-ClashServiceIdentity($p) {
 if (-not $p.Enabled -or $p.Pac -or $p.ClashProxy -ne $true -or $p.Port -le 0 -or $p.Server -notmatch '^(?:127\.0\.0\.1|localhost):[0-9]{1,5}$') {return $false}
 $path=Join-Path $clash 'config.yaml'
 if (-not (Test-Path -LiteralPath $path)) {return $false}
 $m=Select-String -LiteralPath $path -Pattern '^\s*mixed-port\s*:\s*([0-9]+)\s*(?:#.*)?$' | Select-Object -First 1
 if (-not $m -or [int]$m.Matches[0].Groups[1].Value -ne $p.Port) {return $false}
 $svc=Get-CimInstance Win32_Service -Filter "Name='clash_verge_service'"
 $expected=Join-Path $env:ProgramData 'clash-verge-service\bin\clash-verge-service.exe'
 if (-not $svc -or $svc.StartMode -ne 'Auto' -or $svc.StartName -notin @('LocalSystem','NT AUTHORITY\SYSTEM') -or $svc.PathName.Trim('"') -ne $expected) {return $false}
 return $true
}
function Invoke-ClashServiceRecovery([string]$action) {
 $p=Proxy-State
 if ((Physical-State).Kind -ne 'READY' -or -not (Test-ClashServiceIdentity $p) -or (Test-Port $p.Port)) {Log 'SERVICE_RECOVERY_SKIPPED: identity/link/port check';return}
 $c=Clash-State
 $fresh=Service-Decision 'PROXY_PATH_FAULT' $p.Enabled $false $c.GuiRunning $c.CoreRunning $c.ServiceStatus $cfg.AllowClashServiceStart $cfg.AllowClashServiceRestart
 if ($fresh -ne $action) {Log 'SERVICE_RECOVERY_SKIPPED: state changed';return}
 if ($action -eq 'Start') {Start-Service -Name 'clash_verge_service' -ErrorAction Stop;Log 'SERVICE_RECOVERY: requested start of stopped Clash service'}
 elseif ($action -eq 'Restart') {Restart-Service -Name 'clash_verge_service' -ErrorAction Stop;Log 'SERVICE_RECOVERY: restarted Clash service (explicit opt-in; missing core)'}
}
function Test-RecoveryWindow([datetime]$now,[datetime]$last,[int]$minimum,[bool]$attempted) {
 return ((-not $attempted) -and ($now-$last).TotalSeconds -ge $minimum)
}
function Probe-Details([int]$port=0) {
 foreach ($url in $cfg.Targets) {
  $a=@('--disable','--silent','--connect-timeout','3','--max-time','5','--output','NUL','--write-out','%{http_code}')
  if ($port -gt 0) {$a+=@('--proxy',"http://127.0.0.1:$port",'--noproxy','never-match.invalid')} else {$a+=@('--noproxy','*')}
  $a+=$url;$sw=[Diagnostics.Stopwatch]::StartNew();$code='000';$exit=1
  try {$code=[string](& "$env:SystemRoot\System32\curl.exe" @a);$exit=$LASTEXITCODE} catch {} finally {$sw.Stop()}
  [pscustomobject]@{Target=$url;HttpCode=$code;CurlExit=$exit;ElapsedMs=$sw.ElapsedMilliseconds;Success=($exit -eq 0 -and $code -match '^[23][0-9]{2}$')}
 }
}
function Diagnose-Report {
 $h=Health;$p=Proxy-State;$c=Clash-State
 $proxy=@();$direct=@();$dns=@();$controller=$null
 if ($h.State -notin @('NO_PHYSICAL_LINK','LINK_NO_ROUTE','PROXY_UNVERIFIED')) {
  if ($p.Enabled -and $p.Port -gt 0) {$proxy=@(Probe-Details $p.Port)}
  if ((-not $p.Enabled) -or $cfg.AllowDirectDiagnostics) {$direct=@(Probe-Details)}
  foreach ($n in @('www.microsoft.com','www.baidu.com','example.com')) {
   $ok=$false;try {$ok=(@(Resolve-DnsName -Name $n -Type A -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object {Field $_ 'IPAddress' $null}).Count -gt 0)} catch {}
   $dns+=[pscustomobject]@{Name=$n;Success=$ok}
  }
 }
 $tun=@(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ($_.Name+' '+$_.InterfaceDescription) -match 'Wintun|Mihomo|Clash|WireGuard|Tailscale|TAP-Windows|OpenVPN' } | Select-Object -ExpandProperty Name)
 $path=Join-Path $clash 'config.yaml'
 if (Test-Path -LiteralPath $path) {
  $m=Select-String -LiteralPath $path -Pattern '^\s*external-controller\s*:\s*[''"]?(?:127\.0\.0\.1|localhost):([0-9]{1,5})[''"]?\s*(?:#.*)?$' | Select-Object -First 1
  if ($m) {$n=[int]$m.Matches[0].Groups[1].Value;if ($n -ge 1 -and $n -le 65535) {$controller=[pscustomobject]@{Port=$n;Listening=(Test-Port $n)}}}
 }
 [pscustomobject]@{Version='0.2.0';ReadOnly=$true;Health=$h;Clash=$c;ProxyProbes=$proxy;OrdinaryRouteProbes=$direct;DnsProbes=$dns;GatewayPing=(Test-Gateway (Physical-State).Gateway);PossibleTunAdapters=$tun;Controller=$controller;Note='Ordinary-route probes bypass the configured HTTP proxy, not OS-level TUN/VPN. No API keys read.'}
}

if ($SelfTest) {
 $cases=@(
  @('NO_PHYSICAL_LINK',$true,$true,$false,$false,$false,'NO_PHYSICAL_LINK'),
  @('LINK_NO_ROUTE',$true,$true,$false,$false,$false,'LINK_NO_ROUTE'),
  @('READY',$true,$true,$true,$null,$null,'HEALTHY_PROXY'),
  @('READY',$true,$false,$null,$true,$null,'HEALTHY_ROUTE'),
  @('READY',$true,$true,$false,$true,$null,'PROXY_PATH_FAULT'),
  @('READY',$true,$true,$false,$null,$false,'PROXY_FAULT_UNCONFIRMED'),
  @('READY',$true,$true,$false,$false,$false,'DNS_SUSPECTED'),
  @('READY',$true,$false,$null,$false,$true,'UPSTREAM_OR_ROUTE_FAULT'),
  @('READY',$false,$true,$null,$null,$null,'PROXY_UNVERIFIED')
 )
 foreach ($c in $cases) { $actual=Classify $c[0] $c[1] $c[2] $c[3] $c[4] $c[5]; if ($actual -ne $c[6]) { throw "Self-test failed: $actual vs $($c[6])" } }
 $svcCases=@(
  @('PROXY_PATH_FAULT',$true,$false,$true,$false,'Stopped',$true,$false,'Start'),
  @('PROXY_PATH_FAULT',$true,$false,$true,$false,'Running',$true,$false,'None'),
  @('PROXY_PATH_FAULT',$true,$false,$true,$false,'Running',$true,$true,'Restart'),
  @('NO_PHYSICAL_LINK',$true,$false,$true,$false,'Stopped',$true,$true,'None'),
  @('PROXY_PATH_FAULT',$true,$false,$false,$false,'Stopped',$true,$true,'None'),
  @('PROXY_PATH_FAULT',$true,$false,$true,$true,'Stopped',$true,$true,'None'),
  @('PROXY_PATH_FAULT',$true,$true,$true,$false,'Stopped',$true,$true,'None'),
  @('HEALTHY_PROXY',$true,$false,$true,$false,'Stopped',$true,$true,'None'),
  @('PROXY_UNVERIFIED',$true,$false,$true,$false,'Stopped',$true,$true,'None'),
  @('PROXY_PATH_FAULT',$false,$false,$true,$false,'Stopped',$true,$true,'None'),
  @('PROXY_PATH_FAULT',$true,$false,$true,$false,'Stopped',$false,$true,'None'),
  @('PROXY_PATH_FAULT',$true,$false,$true,$false,'Missing',$true,$true,'None')
 )
 foreach ($c in $svcCases) {$a=Service-Decision $c[0] $c[1] $c[2] $c[3] $c[4] $c[5] $c[6] $c[7];if ($a -ne $c[8]) {throw "Service decision failed: $a vs $($c[8])"}}
 $now=[datetime]::UtcNow
 if (-not (Test-RecoveryWindow $now $now.AddMinutes(-16) 900 $false)) {throw 'Cooldown should allow'}
 if (Test-RecoveryWindow $now $now.AddMinutes(-5) 900 $false) {throw 'Cooldown should block'}
 if (Test-RecoveryWindow $now $now.AddMinutes(-16) 900 $true) {throw 'Incident breaker should block'}
 "PASS: $($cases.Count+$svcCases.Count+3) classification/recovery policy cases; no network changes"; return
}
$cfg=Load-Json (Join-Path $root 'config.json')
if ($null -eq $cfg -and ($Once -or $Diagnose)) {$cfg=Load-Json (Join-Path $root 'config.example.json')}
if ($null -eq $cfg -or $cfg.Mode -notin @('Monitor','SafeAuto') -or $cfg.IntervalSec -lt 15 -or $cfg.FailThreshold -lt 3 -or $cfg.CooldownSec -lt 60 -or $cfg.MinDnsFlushIntervalSec -lt 900 -or @($cfg.Targets).Count -lt 2) { throw 'Invalid guard config' }
foreach ($url in $cfg.Targets) { if ($url -notmatch '^https://(?:www\.microsoft\.com|www\.baidu\.com|example\.com)/$') { throw 'Unsupported probe URL' } }
foreach ($n in @('AutoFlushDns','AllowDirectDiagnostics','AllowDirectFallback','AllowClashServiceStart','AllowClashServiceRestart')) { if ((Field $cfg $n $null) -isnot [bool]) { throw "Invalid boolean: $n" } }
$runMode=$cfg.Mode; if ($Mode) { $runMode=$Mode }
if ($Diagnose) {$runMode='Monitor'; Diagnose-Report | ConvertTo-Json -Depth 8;return}
if ($Once) { $runMode='Monitor'; Health | ConvertTo-Json -Depth 5;return }
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$mutex=New-Object System.Threading.Mutex($false,"Local\NetworkGuard-$sid");$owned=$false
try {
 try { $owned=$mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owned=$true }
 if (-not $owned) { return }
 Log "START mode=$runMode interval=$($cfg.IntervalSec)s threshold=$($cfg.FailThreshold) directFallback=$($cfg.AllowDirectFallback)"
 $fail=0;$previous='';$lastAction=[datetime]::MinValue;$heartbeat=[datetime]::MinValue;$lastFlush=[datetime]::MinValue;$script:restoreCount=0
 $r=Load-Json $state; if ($r -and (Field $r 'LastDnsFlushUtc' $null)) { $lastFlush=[datetime]::Parse($r.LastDnsFlushUtc).ToUniversalTime() }
 $lastService=[datetime]::MinValue;$s=Load-Json $serviceState
 if ($s -and (Field $s 'LastServiceActionUtc' $null)) {$lastService=[datetime]::Parse($s.LastServiceActionUtc).ToUniversalTime()}
 $serviceAttempted=$false;$dnsAttempted=$false;$fallbackAttempted=$false;$holdLogged=$false
 $samples=0L;$healthySamples=0L;$recoveryAttempts=0L;$started=[datetime]::UtcNow
 while ($true) {
  try {
   $h=Health;$now=[datetime]::UtcNow;$kind=$h.State;$samples++
   $c=Clash-State
   $h | Add-Member NoteProperty Clash $c
   $action=Service-Decision $kind $h.ProxyEnabled $h.LocalProxyPort $c.GuiRunning $c.CoreRunning $c.ServiceStatus $cfg.AllowClashServiceStart $cfg.AllowClashServiceRestart
   if ($kind -ne $previous -or ($now-$heartbeat).TotalMinutes -ge 5) {
    Log ('STATE '+$kind+' proxy='+$h.ProxyHttps+' direct='+$h.DirectRouteHttps+' dns='+$h.Dns+' gatewayPing='+$h.GatewayPing);$heartbeat=$now
   }
   if ($kind -like 'HEALTHY_*') {
    $fail=0;$healthySamples++;$dnsAttempted=$false;$serviceAttempted=$false;$fallbackAttempted=$false;$holdLogged=$false
    if ($runMode -eq 'SafeAuto') { Restore-Fallback }
   } elseif ($kind -in @('NO_PHYSICAL_LINK','LINK_NO_ROUTE','PROXY_UNVERIFIED')) { $fail=0;$script:restoreCount=0 }
   else {
    $script:restoreCount=0;if ($kind -ne $previous) { $fail=0;$holdLogged=$false };$fail++
    if ($fail -ge $cfg.FailThreshold -and ($now-$lastAction).TotalSeconds -ge $cfg.CooldownSec) {
     if ($runMode -eq 'SafeAuto' -and $action -ne 'None' -and (Test-RecoveryWindow $now $lastService 900 $serviceAttempted)) {
      $serviceAttempted=$true;$lastAction=$now;$lastService=$now;$recoveryAttempts++
      Save-Json $serviceState ([ordered]@{LastServiceActionUtc=$now.ToString('o');Action=$action})
      Invoke-ClashServiceRecovery $action
     } elseif ($runMode -eq 'SafeAuto' -and $kind -eq 'DNS_SUSPECTED' -and $cfg.AutoFlushDns -and (Test-RecoveryWindow $now $lastFlush $cfg.MinDnsFlushIntervalSec $dnsAttempted)) {
      $dnsAttempted=$true;$lastAction=$now;$lastFlush=$now;$recoveryAttempts++
      Save-Json $state ([ordered]@{LastDnsFlushUtc=$now.ToString('o')})
      Clear-DnsClientCache -ErrorAction Stop;Log 'RECOVERY_DNS: local DNS cache cleared; DNS servers unchanged'
     } elseif ($runMode -eq 'SafeAuto' -and $kind -eq 'PROXY_PATH_FAULT' -and $cfg.AllowDirectFallback -and -not $fallbackAttempted) {
      $fallbackAttempted=$true;$lastAction=$now;$recoveryAttempts++;Start-Fallback
     } elseif (-not $holdLogged) { $holdLogged=$true;Log "RECOVERY_HOLD: $kind mode=$runMode; no permitted action" }
    }
   }
   $h | Add-Member NoteProperty ConsecutiveFailures $fail
   $h | Add-Member NoteProperty SessionMetrics ([ordered]@{StartedUtc=$started.ToString('o');Samples=$samples;HealthySamples=$healthySamples;HealthySamplePercent=[math]::Round(100*$healthySamples/$samples,2);RecoveryAttempts=$recoveryAttempts})
   $h | Add-Member NoteProperty DirectFallbackAllowed $cfg.AllowDirectFallback
   $h | Add-Member NoteProperty FallbackActive (Test-Path -LiteralPath $backup)
   Save-Json $status $h;$previous=$kind
  } catch {
   $fail=0;$script:restoreCount=0;$previous=''
   Log ('CHECK_ERROR: '+$_.Exception.GetType().Name+' '+$_.Exception.Message)
   Save-Json $status ([ordered]@{Time=(Get-Date).ToString('o');State='CHECK_ERROR';Mode=$runMode})
  }
  Start-Sleep -Seconds $cfg.IntervalSec
 }
} finally { if ($owned) { $mutex.ReleaseMutex() };$mutex.Dispose() }
