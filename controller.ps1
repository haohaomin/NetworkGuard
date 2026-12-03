# Local Mihomo REST adapter. Never log credentials or raw API responses.
function Read-NGScalar([string]$path,[string]$key) {
 if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {return $null}
 $lines=@(Select-String -LiteralPath $path -Pattern ('^'+[regex]::Escape($key)+'\s*:\s*(.*?)\s*$'))
 if ($lines.Count -ne 1) {return $null}
 $s=$lines[0].Matches[0].Groups[1].Value.Trim()
 if ($s -match '^"([A-Za-z0-9_:.~+/=@!%\-]*)"\s*(?:#.*)?$' -or $s -match "^'([A-Za-z0-9_:.~+/=@!%\-]*)'\s*(?:#.*)?$") {return $Matches[1]}
 if ($s -match '^([A-Za-z0-9_:.~+/=@!%\-]*)\s*(?:#.*)?$') {return $Matches[1]}
 return $null
}
function Get-NGCoreOwner([int]$port) {
 try {
  $listeners=@(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction Stop)
  if ($listeners.Count -ne 1 -or $listeners[0].LocalAddress -ne '127.0.0.1') {return $null}
  $proc=Get-Process -Id $listeners[0].OwningProcess -ErrorAction Stop
  $paths=@((Join-Path $env:ProgramData 'clash-verge-service\cores\verge-mihomo.exe'),(Join-Path $env:ProgramData 'clash-verge-service\cores\mihomo.exe'))
  if ($proc.Path -notin $paths) {return $null}
  return [pscustomobject]@{Pid=$proc.Id;Started=$proc.StartTime.ToUniversalTime().Ticks}
 } catch {return $null}
}
function Get-NGControllerConnection([string]$dir) {
 $effective=Join-Path $dir 'clash-verge.yaml'
 if (-not (Test-Path -LiteralPath $effective -PathType Leaf)) {$effective=Join-Path $dir 'config.yaml'}
 $addr=Read-NGScalar $effective 'external-controller'
 if (-not $addr -or $addr -notmatch '^127\.0\.0\.1:([0-9]{1,5})$') {return $null}
 $port=[int]$Matches[1]
 if ($port -lt 1 -or $port -gt 65535) {return $null}
 $owner=Get-NGCoreOwner $port
 if (-not $owner) {return $null}
 $secret=Read-NGScalar $effective 'secret'
 if ($null -eq $secret) {return $null}
 [pscustomobject]@{Port=$port;Secret=$secret;Pid=$owner.Pid;Started=$owner.Started;ConfigPath=$effective;ConfigTicks=(Get-Item -LiteralPath $effective).LastWriteTimeUtc.Ticks}
}
function Test-NGConnection($connection) {
 if (-not $connection) {return $false}
 $owner=Get-NGCoreOwner $connection.Port
 if (-not $owner -or $owner.Pid -ne $connection.Pid -or $owner.Started -ne $connection.Started) {return $false}
 try {return ((Get-Item -LiteralPath $connection.ConfigPath -ErrorAction Stop).LastWriteTimeUtc.Ticks -eq $connection.ConfigTicks)} catch {return $false}
}
function Invoke-NGApi($connection,[ValidateSet('Read','DisableTun','EnableTun','FlushDns')][string]$action) {
 if (-not (Test-NGConnection $connection)) {throw 'Controller identity or configuration changed'}
 if ($action -ne 'Read' -and -not $connection.Secret) {throw 'Authenticated controller required for mutation'}
 $path='/configs';$method='GET';$body=$null
 switch ($action) {
  'DisableTun' {$method='PATCH';$body='{"tun":{"enable":false}}'}
  'EnableTun' {$method='PATCH';$body='{"tun":{"enable":true}}'}
  'FlushDns' {$method='POST';$path='/cache/dns/flush';$body=''}
 }
 $request=[Net.HttpWebRequest]::Create("http://127.0.0.1:$($connection.Port)$path")
 $request.Proxy=$null;$request.AllowAutoRedirect=$false;$request.Timeout=3500;$request.ReadWriteTimeout=3500
 $request.Method=$method;$request.KeepAlive=$false
 if ($connection.Secret) {$request.Headers['Authorization']='Bearer '+$connection.Secret}
 $response=$null
 try {
  if ($null -ne $body) {
   $bytes=[Text.Encoding]::UTF8.GetBytes($body);$request.ContentType='application/json';$request.ContentLength=$bytes.Length
   if ($bytes.Length -gt 0) {$stream=$request.GetRequestStream();try {$stream.Write($bytes,0,$bytes.Length)} finally {$stream.Dispose()}}
  }
  $response=$request.GetResponse()
  if ($action -ne 'Read') {if ([int]$response.StatusCode -ne 204) {throw 'Unexpected API response'};return $true}
  if ([int]$response.StatusCode -ne 200) {throw 'Unexpected API response'}
  $stream=$response.GetResponseStream()
  $reader=New-Object IO.StreamReader($stream)
  try {
   $buffer=New-Object char[] 4096;$sb=New-Object Text.StringBuilder
   while (($n=$reader.Read($buffer,0,$buffer.Length)) -gt 0) {
    if ($sb.Length+$n -gt 262144) {throw 'Oversized API response'}
    [void]$sb.Append($buffer,0,$n)
   }
   $data=$sb.ToString() | ConvertFrom-Json
   $tun=$null
   if ($data.PSObject.Properties['tun'] -and $data.tun -and $data.tun.PSObject.Properties['enable'] -and $data.tun.enable -is [bool]) {$tun=$data.tun.enable}
   return [pscustomobject]@{TunEnabled=$tun}
  } finally {$reader.Dispose()}
 } catch {throw 'Local controller request failed or returned unsupported data'} finally {if ($response) {$response.Dispose()}}
}
function Get-NGControllerInfo([string]$dir) {
 $c=Get-NGControllerConnection $dir
 if (-not $c) {return [pscustomobject]@{State='UnavailableOrUnverified';Authenticated=$false;TunEnabled=$null;Port=$null}}
 try {
  $runtime=Invoke-NGApi $c Read
  return [pscustomobject]@{State='Ready';Authenticated=[bool]$c.Secret;TunEnabled=$runtime.TunEnabled;Port=$c.Port}
 } catch {return [pscustomobject]@{State='RequestFailed';Authenticated=$false;TunEnabled=$null;Port=$c.Port}}
}
function Test-NGTunPolicy($kind,$allow,$physical,$gateway,$configured,$actual,$auth,$otherVpn,$alreadyPending) {
 return ($allow -and $kind -in @('UPSTREAM_OR_ROUTE_FAULT','DNS_SUSPECTED') -and $physical -eq 'READY' -and $gateway -eq $true -and $configured -eq $true -and $actual -eq $true -and $auth -eq $true -and -not $otherVpn -and -not $alreadyPending)
}
# Dependency-injected state machine: tests use fake runtime, never a live tunnel.
function Invoke-NGTunTrial([scriptblock]$read,[scriptblock]$disable,[scriptblock]$enable,[scriptblock]$probe,[scriptblock]$unchanged) {
 try {if ((& $read) -ne $true -or -not (& $unchanged)) {return 'Skipped'}} catch {return 'Skipped'}
 try {[void](& $disable)} catch {}
 try {
  if (-not (& $unchanged)) {return 'Uncertain'}
  $actual=& $read
  if ($actual -eq $true) {return 'NotChanged'}
  if ($actual -ne $false) {return 'Uncertain'}
  if ((& $probe) -and (& $unchanged) -and ((& $read) -eq $false)) {return 'RecoveredTunOff'}
 } catch {}
 # Failed trial: attempt rollback only against the same verified process/config.
 try {
  if (-not (& $unchanged) -or ((& $read) -ne $false)) {return 'Uncertain'}
  [void](& $enable)
  if ((& $unchanged) -and ((& $read) -eq $true)) {return 'RolledBack'}
 } catch {}
 return 'Uncertain'
}
