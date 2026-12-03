[CmdletBinding()]
param([ValidateSet('Monitor','SafeAuto')][string]$Mode,[switch]$Once,[switch]$SelfTest,[switch]$Diagnose)
Set-StrictMode -Version 2
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
. (Join-Path $root 'settings-lib.ps1')
. (Join-Path $root 'policy-lib.ps1')
. (Join-Path $root 'controller.ps1')
. (Join-Path $root 'history-lib.ps1')
. (Join-Path $root 'probe-lib.ps1')
$log=Join-Path $root 'guard.log'
$status=Join-Path $root 'status.json'
$state=Join-Path $root 'recovery-state.json'
$serviceState=Join-Path $root 'service-state.json'
$apiState=Join-Path $root 'api-dns-state.json'
$tunState=Join-Path $root 'tun-state.json'
$backup=Join-Path $root 'proxy-fallback.json'
$key='HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
$clash=Join-Path $env:APPDATA 'io.github.clash-verge-rev.clash-verge-rev'
function Field($o,[string]$n,$default=$null) {
 if ($null -ne $o -and $null -ne $o.PSObject.Properties[$n]) { return $o.PSObject.Properties[$n].Value }; return $default
}
function Save-Json($path,$o) {
 Write-NGJson $path $o
}
function Load-Json($path) {
 if (Test-Path -LiteralPath $path) { return (Get-Content -LiteralPath $path -Raw | ConvertFrom-Json) }; return $null
}
function Log([string]$s) {
 if ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -ge 2MB) { Move-Item -LiteralPath $log -Destination "$log.1" -Force }
 ('{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$s) | Add-Content -LiteralPath $log -Encoding UTF8
 if ($cfg.EnableHistory -and $s -match '^(RECOVERY_DNS|SERVICE_RECOVERY|PROXY_FALLBACK|PROXY_RESTORED|API_DNS_FLUSH|TUN_[A-Z_]+):') {
  Write-NGHistory $root 'Recovery' $Matches[1]
 }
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
function Test-Https([int]$port=0,[switch]$BaseOnly) {
 foreach ($url in $cfg.Targets) {
  if ((Invoke-NGProbe $url $port).Success) {return $true}
 }
 if (-not $BaseOnly -and $port -gt 0 -and $cfg.EnableGoogleCheck) {return (Get-NGGoogleObservation $port $cfg.GoogleIntervalSec $true).Success}
 return $false
}
function Test-Dns {
 foreach ($n in @($cfg.Targets | ForEach-Object {([uri]$_).DnsSafeHost} | Select-Object -Unique)) {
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
 $portOk=$null;$proxyOk=$null;$directOk=$null;$dnsOk=$null;$gwOk=$null;$google=$null
 if ($link.Kind -eq 'READY' -and $supported) {
  if ($p.Enabled) {
   $portOk=Test-Port $p.Port; $proxyOk=$false
   if ($portOk) {
    $proxyOk=Test-Https $p.Port -BaseOnly
    if ($cfg.EnableGoogleCheck) {
     $google=Get-NGGoogleObservation $p.Port $cfg.GoogleIntervalSec (-not $proxyOk)
     if ($google.Success) {$proxyOk=$true}
    }
   }
   if (-not $proxyOk -and $cfg.AllowDirectDiagnostics) { $directOk=Test-Https -BaseOnly }
  } else {
   $directOk=Test-Https -BaseOnly
   if ($cfg.EnableGoogleCheck) {
    $google=Get-NGGoogleObservation 0 $cfg.GoogleIntervalSec (-not $directOk)
    if ($google.Success) {$directOk=$true}
   }
  }
  if ($proxyOk -ne $true -and $directOk -ne $true) { $dnsOk=Test-Dns; $gwOk=Test-Gateway $link.Gateway }
 }
 if (-not $google) {$script:NGGoogleCache=$null}
 $kind=Classify $link.Kind $supported $p.Enabled $proxyOk $directOk $dnsOk
 [pscustomobject]@{Version=$NGVersion;Time=(Get-Date).ToString('o');State=$kind;Mode=$runMode;PhysicalAdapters=$link.Names;GatewayPing=$gwOk;ProxyEnabled=$p.Enabled;ProxyPort=$p.Port;ProxyGuard=$p.Guard;TunConfigured=$p.Tun;LocalProxyPort=$portOk;ProxyHttps=$proxyOk;DirectRouteHttps=$directOk;Dns=$dnsOk;GoogleProbe=$google;ProbeStatus=[ordered]@{ProxyPort=(ConvertTo-NGProbeStatus $portOk);Proxy=(ConvertTo-NGProbeStatus $proxyOk);Ordinary=(ConvertTo-NGProbeStatus $directOk);Dns=(ConvertTo-NGProbeStatus $dnsOk);Gateway=(ConvertTo-NGProbeStatus $gwOk)}}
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
 return ($virtual.Count -eq 0 -and -not (Test-OtherVpn))
}
function Start-Fallback {
 if (-not $cfg.AllowDirectFallback -or -not $cfg.AllowDirectDiagnostics -or (Test-Path -LiteralPath $backup)) { return }
 if ((Physical-State).Kind -ne 'READY') {return}
 $p=Proxy-State
 if (-not $p.Enabled -or -not (Can-Fallback $p)) { Log 'FALLBACK_SKIPPED: guard/TUN/config conditions not satisfied';return }
 if (-not (Test-Https)) { return }; if ((Test-Port $p.Port) -and (Test-Https $p.Port)) { return }
 $current=Proxy-State
 if (-not $current.Enabled -or $current.Server -ne $p.Server -or -not (Can-Fallback $current) -or (Physical-State).Kind -ne 'READY') {return}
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
 $urls=@($cfg.Targets)
 if($cfg.EnableGoogleCheck){$urls+=Get-NGGoogleUrl}
 foreach ($url in $urls) {Invoke-NGProbe $url $port}
}
function Diagnose-Report {
 $h=Health;$p=Proxy-State;$c=Clash-State
 $proxy=@();$direct=@();$dns=@();$controller=$null
 if ($h.State -notin @('NO_PHYSICAL_LINK','LINK_NO_ROUTE','PROXY_UNVERIFIED')) {
  if ($p.Enabled -and $p.Port -gt 0) {$proxy=@(Probe-Details $p.Port)}
  if ((-not $p.Enabled) -or $cfg.AllowDirectDiagnostics) {$direct=@(Probe-Details)}
  $names=@($cfg.Targets|ForEach-Object {([uri]$_).DnsSafeHost})
  if($cfg.EnableGoogleCheck){$names+='www.google.com'}
  foreach ($n in @($names|Select-Object -Unique)) {
   $ok=$false;try {$ok=(@(Resolve-DnsName -Name $n -Type A -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object {Field $_ 'IPAddress' $null}).Count -gt 0)} catch {}
   $dns+=[pscustomobject]@{Name=$n;Success=$ok}
  }
 }
 $tun=@(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and ($_.Name+' '+$_.InterfaceDescription) -match 'Wintun|Mihomo|Clash|WireGuard|Tailscale|TAP-Windows|OpenVPN' } | Select-Object -ExpandProperty Name)
 $controller=Get-NGControllerInfo $clash
 [pscustomobject]@{Version=$NGVersion;ReadOnly=$true;Health=$h;Clash=$c;ProxyProbes=$proxy;OrdinaryRouteProbes=$direct;DnsProbes=$dns;GatewayPing=(Test-Gateway (Physical-State).Gateway);PossibleTunAdapters=$tun;Controller=$controller;Note='Ordinary-route probes bypass the HTTP proxy, not OS-level TUN/VPN. Controller credentials are never included.'}
}

function Test-OtherVpn {
 # Fail closed for any active nonphysical adapter other than recognized Clash TUN.
 try {
  $physical=@(Get-NetAdapter -Physical | ForEach-Object ifIndex)
  return (@(Get-NetAdapter | Where-Object { $_.Status -eq 'Up' -and $_.ifIndex -notin $physical -and ($_.Name+' '+$_.InterfaceDescription) -notmatch 'Mihomo|Clash' }).Count -gt 0)
 } catch {return $true}
}
function Invoke-TunRecovery {
 $prior=Load-Json $tunState
 if ($prior -and ((Field $prior 'Result' '') -in @('Pending','Uncertain','RecoveredTunOff'))) {return 'Pending'}
 if ($prior -and (Field $prior 'LastTunActionUtc' $null) -and ([datetime]::UtcNow-[datetime]::Parse($prior.LastTunActionUtc).ToUniversalTime()).TotalSeconds -lt 1800) {return 'Skipped'}
 $fresh=Health;$link=Physical-State;$conn=Get-NGControllerConnection $clash
 if (-not $conn -or -not $conn.Secret) {return 'Skipped'}
 try {$actual=(Invoke-NGApi $conn Read).TunEnabled} catch {return 'Skipped'}
 if (-not (Test-NGTunPolicy $fresh.State $cfg.AllowTunRecovery $link.Kind $fresh.GatewayPing $fresh.TunConfigured $actual ([bool]$conn.Secret) (Test-OtherVpn) $false)) {return 'Skipped'}
 $now=[datetime]::UtcNow
 # Persist intent before mutation; Pending/Uncertain/RecoveredTunOff block subsequent trials.
 Save-Json $tunState ([ordered]@{LastTunActionUtc=$now.ToString('o');BeforeEnabled=$true;Result='Pending'})
 $result=Invoke-NGTunTrial { (Invoke-NGApi $conn Read).TunEnabled } { Invoke-NGApi $conn DisableTun } { Invoke-NGApi $conn EnableTun } {
  $test=Health
  return ($test.State -like 'HEALTHY_*')
 } { (Test-NGConnection $conn) -and ((Flag 'enable_tun_mode') -eq $true) }
 Save-Json $tunState ([ordered]@{LastTunActionUtc=$now.ToString('o');BeforeEnabled=$true;Result=$result})
 Log ('TUN_'+$result.ToUpperInvariant()+': runtime TUN trial result; see local tun-state.json')
 return $result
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
$configPath=Join-Path $root 'config.json'
if (-not (Test-Path -LiteralPath $configPath) -and ($Once -or $Diagnose)) {$configPath=Join-Path $root 'config.example.json'}
$initialConfig=Read-NGConfigSnapshot $configPath
$cfg=$initialConfig.Config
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
 $lastApi=[datetime]::MinValue;$s=Load-Json $apiState
 if ($s -and (Field $s 'LastApiDnsUtc' $null)) {$lastApi=[datetime]::Parse($s.LastApiDnsUtc).ToUniversalTime()}
 $lastTun=[datetime]::MinValue;$s=Load-Json $tunState;$tunBlocked=$false
 if ($s -and (Field $s 'LastTunActionUtc' $null)) {
  $lastTun=[datetime]::Parse($s.LastTunActionUtc).ToUniversalTime()
  $tunBlocked=$s.Result -in @('Pending','Uncertain','RecoveredTunOff')
 }
 $serviceAttempted=$false;$dnsAttempted=$false;$fallbackAttempted=$false;$holdLogged=$false
 $apiAttempted=$false;$tunAttempted=$false;$historyAt=[datetime]::MinValue
 $controllerAt=[datetime]::MinValue;$controller=$null
 $previousGoogle=''
 $samples=0L;$healthySamples=0L;$recoveryAttempts=0L;$started=[datetime]::UtcNow
 $configRevision='';$configRejected=$false
 $ackPath=Join-Path $root 'config-ack.json'
 while ($true) {
  try {
   # Only apply validated configuration at a cycle boundary, not during a repair.
   # Preserve incident limits/cooldowns, but reset the consecutive-failure threshold.
   try {
    $snapshot=Read-NGConfigSnapshot $configPath
    if ($snapshot.Hash -ne $configRevision -or $configRejected) {
     $cfg=$snapshot.Config
     $runMode=$cfg.Mode;if($Mode){$runMode=$Mode}
     Save-Json $ackPath ([ordered]@{Version=$NGVersion;Revision=$snapshot.Hash;Time=[datetime]::UtcNow.ToString('o');Pid=$PID;Mode=$runMode})
     $configRevision=$snapshot.Hash;$configRejected=$false
     $fail=0;$script:restoreCount=0
     Log ('CONFIG_APPLIED: revision='+$configRevision.Substring(0,12)+' mode='+$runMode)
    }
   }catch{
    if(-not $configRejected){Log 'CONFIG_REJECTED: invalid or unreadable config; recovery paused'}
    $configRejected=$true;$runMode='Monitor';$fail=0
   }
   $h=Health;$now=[datetime]::UtcNow;$kind=$h.State;$samples++
   $c=Clash-State
   $h | Add-Member NoteProperty Clash $c
   if (($now-$controllerAt).TotalSeconds -ge 60 -or $kind -ne $previous) {
    $controller=Get-NGControllerInfo $clash;$controllerAt=$now
   }
   $h | Add-Member NoteProperty Controller $controller
   $googleStatus='NotTested';$googleKey='NotTested'
   if($h.GoogleProbe){$googleStatus=$h.GoogleProbe.Status;$googleKey="$($h.GoogleProbe.Route):$googleStatus"}
   if($googleKey -ne $previousGoogle){
    if($cfg.EnableGoogleCheck){Log "GOOGLE_STATUS: $googleKey"}
    $previousGoogle=$googleKey
   }
   if ($cfg.EnableHistory) {
    if ($kind -ne $previous) {Write-NGHistory $root 'Transition' $kind}
    if (($now-$historyAt).TotalSeconds -ge $cfg.HistoryIntervalSec) {Write-NGHistory $root 'Sample' $kind;$historyAt=$now}
   }
   $action=Service-Decision $kind $h.ProxyEnabled $h.LocalProxyPort $c.GuiRunning $c.CoreRunning $c.ServiceStatus $cfg.AllowClashServiceStart $cfg.AllowClashServiceRestart
   if ($kind -ne $previous -or ($now-$heartbeat).TotalMinutes -ge 5) {
    Log ('STATE '+$kind+' proxy='+$h.ProbeStatus.Proxy+' ordinary='+$h.ProbeStatus.Ordinary+' dns='+$h.ProbeStatus.Dns+' gateway='+$h.ProbeStatus.Gateway+' google='+$googleStatus);$heartbeat=$now
   }
   if ($kind -like 'HEALTHY_*') {
    $fail=0;$healthySamples++;$dnsAttempted=$false;$serviceAttempted=$false;$fallbackAttempted=$false;$holdLogged=$false;$apiAttempted=$false;$tunAttempted=$false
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
     } elseif ($runMode -eq 'SafeAuto' -and $kind -eq 'DNS_SUSPECTED' -and $cfg.AllowApiDnsFlush -and $controller.Authenticated -and (Test-RecoveryWindow $now $lastApi 900 $apiAttempted)) {
      $apiAttempted=$true;$lastAction=$now;$lastApi=$now;$recoveryAttempts++
      Save-Json $apiState ([ordered]@{LastApiDnsUtc=$now.ToString('o')})
      try {
       $conn=Get-NGControllerConnection $clash
       if ($conn -and $conn.Secret) {[void](Invoke-NGApi $conn FlushDns);Log 'API_DNS_FLUSH: Mihomo DNS cache cleared'}
      } catch {Log 'API_DNS_FLUSH_FAILED: local controller request failed'}
     } elseif ($runMode -eq 'SafeAuto' -and $kind -in @('UPSTREAM_OR_ROUTE_FAULT','DNS_SUSPECTED') -and $cfg.AllowTunRecovery -and $h.GatewayPing -eq $true -and $h.TunConfigured -eq $true -and $controller.Authenticated -and $controller.TunEnabled -eq $true -and -not $tunBlocked -and (Test-RecoveryWindow $now $lastTun 1800 $tunAttempted)) {
      $tunAttempted=$true;$lastAction=$now;$lastTun=$now;$recoveryAttempts++
      $result=Invoke-TunRecovery
      $tunBlocked=$result -in @('Pending','Uncertain','RecoveredTunOff')
     } elseif ($runMode -eq 'SafeAuto' -and $kind -eq 'PROXY_PATH_FAULT' -and $cfg.AllowDirectFallback -and -not $fallbackAttempted) {
      $fallbackAttempted=$true;$lastAction=$now;$recoveryAttempts++;Start-Fallback
     } elseif (-not $holdLogged) { $holdLogged=$true;Log "RECOVERY_HOLD: $kind mode=$runMode; no permitted action" }
    }
   }
   $h | Add-Member NoteProperty ConsecutiveFailures $fail
   $h | Add-Member NoteProperty SessionMetrics ([ordered]@{StartedUtc=$started.ToString('o');Samples=$samples;HealthySamples=$healthySamples;HealthySamplePercent=[math]::Round(100*$healthySamples/$samples,2);RecoveryAttempts=$recoveryAttempts})
   $h | Add-Member NoteProperty DirectFallbackAllowed $cfg.AllowDirectFallback
   $h | Add-Member NoteProperty FallbackActive (Test-Path -LiteralPath $backup)
   $h | Add-Member NoteProperty TunTrialBlocked $tunBlocked
   $h | Add-Member NoteProperty ConfigRevision $configRevision
   $h | Add-Member NoteProperty ConfigRejected $configRejected
   Save-Json $status $h;$previous=$kind
  } catch {
   $fail=0;$script:restoreCount=0;$previous=''
   Log ('CHECK_ERROR: '+$_.Exception.GetType().Name)
   if ($cfg.EnableHistory -and ([datetime]::UtcNow-$historyAt).TotalSeconds -ge $cfg.HistoryIntervalSec) {Write-NGHistory $root 'Sample' 'CHECK_ERROR';$historyAt=[datetime]::UtcNow}
   Save-Json $status ([ordered]@{Version=$NGVersion;Time=(Get-Date).ToString('o');State='CHECK_ERROR';Mode=$runMode;ConsecutiveFailures=0;ConfigRevision=$configRevision;ConfigRejected=$configRejected})
  }
  # Wake promptly for new config even with a long interval; probes themselves remain bounded.
  $delay=[Diagnostics.Stopwatch]::StartNew()
  while($delay.Elapsed.TotalSeconds -lt $cfg.IntervalSec){
   Start-Sleep -Milliseconds 1000
   try{
    if($configRejected){[void](Read-NGConfigSnapshot $configPath);break}
    if((Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash -ine $configRevision){break}
   }catch{if(-not $configRejected){break}}
  }
  $delay.Stop()
 }
} finally { if ($owned) { $mutex.ReleaseMutex() };$mutex.Dispose() }
