[CmdletBinding()]
param([switch]$Start,[switch]$SafeAuto)
$ErrorActionPreference='Stop'
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {throw 'Run in administrator PowerShell'}
$root=Join-Path $env:ProgramFiles 'NetworkGuard'
$guard=Join-Path $root 'guard.ps1'
$files=@('guard.ps1','install.ps1','uninstall.ps1','config.example.json','README.md','README.en.md','LICENSE','CHANGELOG.md','SECURITY.md')
$old=Get-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue
if ($old -and -not ($old.Actions.Arguments -like "*$guard*")) {throw 'Unrelated task named NetworkGuard'}
if ($old -and $old.Principal.UserId -notin @($identity.Name,$env:USERNAME,$identity.User.Value)) {throw 'Task belongs to another user'}
if (-not (Test-Path -LiteralPath $root)) {New-Item -ItemType Directory -Path $root | Out-Null}
if ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe installation directory'}
foreach ($a in (Get-Acl -LiteralPath $root).GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
 $sid=$a.IdentityReference.Value
 if ($sid -in @('S-1-1-0','S-1-5-11','S-1-5-32-545') -and $a.AccessControlType -eq 'Allow' -and ($a.FileSystemRights -band ([Security.AccessControl.FileSystemRights]::WriteData -bor [Security.AccessControl.FileSystemRights]::AppendData -bor [Security.AccessControl.FileSystemRights]::ChangePermissions -bor [Security.AccessControl.FileSystemRights]::TakeOwnership))) {throw 'Unsafe writable installation ACL'}
}
foreach ($f in ($files+@('config.json','status.json','guard.log','guard.log.1','recovery-state.json','service-state.json','proxy-fallback.json'))) {
 $p=Join-Path $root $f
 if ((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p).Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw "Unsafe reparse point: $f"}
}
foreach ($f in $files) {if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $f) -PathType Leaf)) {throw "Missing source file: $f"}}
foreach ($f in @('guard.ps1','install.ps1','uninstall.ps1')) {
 $tokens=$null;$errors=$null
 [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $f),[ref]$tokens,[ref]$errors)
 if ($errors) {throw "Syntax error: $f"}
}
& (Join-Path $PSScriptRoot 'guard.ps1') -SelfTest
$cfgFile=Join-Path $root 'config.json'
$cfg=Get-Content (Join-Path $PSScriptRoot 'config.example.json') -Raw | ConvertFrom-Json
if (Test-Path $cfgFile) {
 $prior=Get-Content $cfgFile -Raw | ConvertFrom-Json
 foreach ($p in $cfg.PSObject.Properties) {
  if ($null -ne $prior.PSObject.Properties[$p.Name]) {$cfg.PSObject.Properties[$p.Name].Value=$prior.PSObject.Properties[$p.Name].Value}
 }
}
if ($SafeAuto) {$cfg.Mode='SafeAuto'}
$backupRoot=Join-Path $root ('backup-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$existing=@(($files+@('config.json','README.txt')) | Where-Object {Test-Path -LiteralPath (Join-Path $root $_)})
if ($existing.Count -gt 0) {
 New-Item -ItemType Directory -Path $backupRoot | Out-Null
 foreach ($f in $existing) {Copy-Item -LiteralPath (Join-Path $root $f) -Destination $backupRoot}
}
$wasRunning=($old -and $old.State -eq 'Running')
try {
 if ($wasRunning) {
  Stop-ScheduledTask -TaskName NetworkGuard
  for($i=0;$i -lt 15;$i++) {if ((Get-ScheduledTask -TaskName NetworkGuard).State -ne 'Running') {break};Start-Sleep -Seconds 1}
  if ((Get-ScheduledTask -TaskName NetworkGuard).State -eq 'Running') {throw 'Old task did not stop'}
 }
 if ($PSScriptRoot -ne $root) {foreach ($f in $files) {Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination (Join-Path $root $f) -Force}}
 $cfg | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $cfgFile -Encoding UTF8
 $result=& $guard -Once | ConvertFrom-Json
 if ($result.State -eq 'CHECK_ERROR') {throw 'Installed dry-run failed'}
 $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $arguments='-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "'+$guard+'"'
 $action=New-ScheduledTaskAction -Execute $exe -Argument $arguments -WorkingDirectory $root
 $trigger=New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
 $principal=New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Highest
 $settings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit ([timespan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
 Register-ScheduledTask -TaskName NetworkGuard -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'NetworkGuard: conservative network monitoring and limited recovery' -Force | Out-Null
 if ($Start -or $wasRunning) {Start-ScheduledTask -TaskName NetworkGuard}
 $result | ConvertTo-Json -Depth 6
 Get-ScheduledTask -TaskName NetworkGuard | Select TaskName,State
 if (Test-Path $backupRoot) {"Previous source/config backup: $backupRoot"}
} catch {
 $failure=$_
 if ($old) {
  Stop-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue
  foreach ($f in $existing) {Copy-Item -LiteralPath (Join-Path $backupRoot $f) -Destination (Join-Path $root $f) -Force}
  foreach ($f in ($files+@('config.json') | Where-Object {$_ -notin $existing})) {Remove-Item -LiteralPath (Join-Path $root $f) -Force -ErrorAction SilentlyContinue}
  if ($wasRunning) {Start-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue}
 } else {Unregister-ScheduledTask -TaskName NetworkGuard -Confirm:$false -ErrorAction SilentlyContinue}
 throw $failure
}
