param([switch]$RestoreProxy,[switch]$Purge)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'settings-lib.ps1')
. (Join-Path $PSScriptRoot 'policy-lib.ps1')
$root=$PSScriptRoot
if ($root -ne (Get-NGInstallRoot)) {throw 'Run uninstall from the registered installed directory'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {throw 'Run in administrator PowerShell'}
$policyMutex=Get-NGPolicyMutex;$policyOwned=$false
try{
 try{$policyOwned=$policyMutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$policyOwned=$true}
 if(-not $policyOwned){throw 'Another NetworkGuard policy or installation operation is running'}
$task=Get-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue
if ($task -and -not ($task.Actions.Arguments -like "*$(Join-Path $root 'guard.ps1')*")) { throw 'Existing unrelated task; refusing remove' }
$tray=Get-ScheduledTask -TaskName NetworkGuardTray -ErrorAction SilentlyContinue
if ($tray -and -not ($tray.Actions.Arguments -like "*$(Join-Path $root 'tray.ps1')*")) {throw 'Existing unrelated tray task'}
foreach ($t in @($task,$tray)) {
 if ($t -and $t.Principal.UserId -notin @($identity.Name,$env:USERNAME,$identity.User.Value)) {throw 'Task belongs to another user'}
}
$tunFile=Join-Path $root 'tun-state.json'
if (Test-Path -LiteralPath $tunFile) {
 $tun=Get-Content -LiteralPath $tunFile -Raw | ConvertFrom-Json
 if ($tun.Result -in @('Pending','Uncertain','RecoveredTunOff')) {
  Write-Warning 'TUN trial needs manual review in Clash; no automatic TUN changes during uninstall.'
  if ($Purge) {throw 'Review pending TUN trial before purging its state'}
 }
}
if ($Purge -and -not $RestoreProxy -and (Test-Path -LiteralPath (Join-Path $root 'proxy-fallback.json'))) {throw 'Review proxy backup before purging'}
foreach ($t in @($task,$tray)) {
 if ($t) {
  if ($t.State -eq 'Running') {Stop-ScheduledTask -TaskName $t.TaskName}
  for($i=0;$i -lt 15;$i++) {if ((Get-ScheduledTask -TaskName $t.TaskName).State -ne 'Running') {break};Start-Sleep -Seconds 1}
  if ((Get-ScheduledTask -TaskName $t.TaskName).State -eq 'Running') {throw 'Task failed to stop'}
  Unregister-ScheduledTask -TaskName $t.TaskName -Confirm:$false
 }
}
$backup=Join-Path $root 'proxy-fallback.json'
if (Test-Path -LiteralPath $backup) {
 if (-not $RestoreProxy) { Write-Warning 'Pending fallback backup; use -RestoreProxy if desired';if ($Purge) { throw 'Refusing purge pending backup' } }
 else {
  $b=Get-Content -LiteralPath $backup -Raw | ConvertFrom-Json
  $key='HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings';$p=Get-ItemProperty -LiteralPath $key
  if ($p.ProxyServer -ne $b.ProxyServer -or $p.AutoConfigURL) { throw 'Proxy settings changed; refusing overwrite' }
  if ($p.ProxyEnable -eq 0) {
   Set-ItemProperty -LiteralPath $key -Name ProxyEnable -Value 1
   Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class NGRefresh {
 [DllImport("wininet.dll")] public static extern bool InternetSetOption(IntPtr h,int o,IntPtr b,int l);
}
'@
   [void][NGRefresh]::InternetSetOption([IntPtr]::Zero,39,[IntPtr]::Zero,0)
   [void][NGRefresh]::InternetSetOption([IntPtr]::Zero,37,[IntPtr]::Zero,0)
  }
  Move-Item -LiteralPath $backup -Destination "$backup.closed" -Force
 }
}
if ($Purge) {
 Remove-Item -LiteralPath $root -Recurse -Force
 $rk='HKLM:\SOFTWARE\NetworkGuard'
 if (Test-Path -LiteralPath $rk) {
  $p=Get-ItemProperty -LiteralPath $rk -ErrorAction Stop
  if ($p.PSObject.Properties['InstallRoot'] -and $p.InstallRoot -eq $root) {Remove-ItemProperty -LiteralPath $rk -Name InstallRoot -ErrorAction Stop}
 }
}
'NetworkGuard watchdog and tray tasks removed. Scripts and logs retained unless -Purge.'
}finally{if($policyOwned){$policyMutex.ReleaseMutex()};$policyMutex.Dispose()}
