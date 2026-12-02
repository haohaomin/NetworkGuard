param([switch]$RestoreProxy,[switch]$Purge)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
if ($root -ne (Join-Path $env:ProgramFiles 'NetworkGuard')) {throw 'Run uninstall from the installed Program Files directory'}
$task=Get-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue
if ($task -and -not ($task.Actions.Arguments -like "*$(Join-Path $root 'guard.ps1')*")) { throw 'Existing unrelated task; refusing remove' }
if ($task) { Stop-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName NetworkGuard -Confirm:$false }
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
if ($Purge) { Remove-Item -LiteralPath $root -Recurse -Force }
'NetworkGuard task removed. Scripts and logs retained unless -Purge.'
