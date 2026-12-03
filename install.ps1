[CmdletBinding()]
param([switch]$Start,[switch]$SafeAuto,[switch]$NoTray,[ValidateSet('auto','zh-CN','en-US')][string]$Language)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'settings-lib.ps1')
. (Join-Path $PSScriptRoot 'policy-lib.ps1')
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {throw 'Run in administrator PowerShell'}
$policyMutex=Get-NGPolicyMutex;$policyOwned=$false
try {
 try{$policyOwned=$policyMutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$policyOwned=$true}
 if(-not $policyOwned){throw 'Another NetworkGuard policy or installation operation is running'}
$root=Get-NGInstallRoot
$guard=Join-Path $root 'guard.ps1'
$files=@('guard.ps1','controller.ps1','settings-lib.ps1','history-lib.ps1','localization.ps1','probe-lib.ps1','wpf-ui.ps1','workbench.ps1','policy-lib.ps1','preferences-lib.ps1','apply-settings.ps1','report.ps1','tray.ps1','update.ps1','install.ps1','uninstall.ps1','config.example.json','README.md','README.en.md','LICENSE','CHANGELOG.md','SECURITY.md')
$old=Get-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue
if ($old -and -not ($old.Actions.Arguments -like "*$guard*")) {throw 'Unrelated task named NetworkGuard'}
if ($old -and $old.Principal.UserId -notin @($identity.Name,$env:USERNAME,$identity.User.Value)) {throw 'Task belongs to another user'}
$trayFile=Join-Path $root 'tray.ps1'
$oldTray=Get-ScheduledTask -TaskName NetworkGuardTray -ErrorAction SilentlyContinue
if ($oldTray -and ($oldTray.Actions.Arguments -notlike "*$trayFile*" -or $oldTray.Principal.UserId -notin @($identity.Name,$env:USERNAME,$identity.User.Value))) {throw 'Unrelated tray task'}
$oldXml=$null;$oldTrayXml=$null
if ($old) {$oldXml=Export-ScheduledTask -TaskName NetworkGuard}
if ($oldTray) {$oldTrayXml=Export-ScheduledTask -TaskName NetworkGuardTray}
if (-not (Test-Path -LiteralPath $root)) {New-Item -ItemType Directory -Path $root | Out-Null}
if ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe installation directory'}
foreach ($a in (Get-Acl -LiteralPath $root).GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
 $sid=$a.IdentityReference.Value
 if ($sid -in @('S-1-1-0','S-1-5-11','S-1-5-32-545') -and $a.AccessControlType -eq 'Allow' -and ($a.FileSystemRights -band ([Security.AccessControl.FileSystemRights]::WriteData -bor [Security.AccessControl.FileSystemRights]::AppendData -bor [Security.AccessControl.FileSystemRights]::ChangePermissions -bor [Security.AccessControl.FileSystemRights]::TakeOwnership))) {throw 'Unsafe writable installation ACL'}
}
foreach ($f in ($files+@('config.json','config-ack.json','status.json','guard.log','guard.log.1','recovery-state.json','service-state.json','proxy-fallback.json','api-dns-state.json','tun-state.json','history.ndjson','history.ndjson.1','history.ndjson.2','history.ndjson.3'))) {
 $p=Join-Path $root $f
 if ((Test-Path -LiteralPath $p) -and ((Get-Item -LiteralPath $p).Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw "Unsafe reparse point: $f"}
}
foreach ($f in $files) {if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $f) -PathType Leaf)) {throw "Missing source file: $f"}}
foreach ($f in ($files | Where-Object {$_ -like '*.ps1'})) {
 $tokens=$null;$errors=$null
 [void][System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $f),[ref]$tokens,[ref]$errors)
 if ($errors) {throw "Syntax error: $f"}
}
& (Join-Path $PSScriptRoot 'guard.ps1') -SelfTest
& (Join-Path $PSScriptRoot 'apply-settings.ps1') -SelfTest
& (Join-Path $PSScriptRoot 'update.ps1') -SelfTest
if (-not $NoTray) {& (Join-Path $PSScriptRoot 'tray.ps1') -SelfTest}
$cfgFile=Join-Path $root 'config.json'
$cfg=Get-Content (Join-Path $PSScriptRoot 'config.example.json') -Raw | ConvertFrom-Json
if (Test-Path $cfgFile) {
 $prior=Get-Content $cfgFile -Raw | ConvertFrom-Json
 $cfg=Merge-NGConfig $cfg $prior
}
if ($SafeAuto) {$cfg.Mode='SafeAuto'}
if ($Language) {$cfg.Language=$Language}
[void](Test-NGConfig $cfg)
$backupRoot=Join-Path $root ('backup-'+(Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
$existing=@(($files+@('config.json','README.txt')) | Where-Object {Test-Path -LiteralPath (Join-Path $root $_)})
if ($existing.Count -gt 0) {
 New-Item -ItemType Directory -Path $backupRoot | Out-Null
 foreach ($f in $existing) {Copy-Item -LiteralPath (Join-Path $root $f) -Destination $backupRoot}
}
$wasRunning=($old -and $old.State -eq 'Running')
$trayWasRunning=($oldTray -and $oldTray.State -eq 'Running')
$trial=Read-NGJson (Join-Path $root 'tun-state.json')
if($trial -and $trial.Result -eq 'Pending'){throw 'A TUN trial is pending; resolve it before upgrading'}
try {
 if ($trayWasRunning) {Stop-ScheduledTask -TaskName NetworkGuardTray}
 if ($trayWasRunning) {
  for($i=0;$i -lt 15;$i++) {if ((Get-ScheduledTask -TaskName NetworkGuardTray).State -ne 'Running') {break};Start-Sleep -Seconds 1}
  if ((Get-ScheduledTask -TaskName NetworkGuardTray).State -eq 'Running') {throw 'Old tray did not stop'}
 }
 if ($wasRunning) {
  Stop-ScheduledTask -TaskName NetworkGuard
  for($i=0;$i -lt 15;$i++) {if ((Get-ScheduledTask -TaskName NetworkGuard).State -ne 'Running') {break};Start-Sleep -Seconds 1}
  if ((Get-ScheduledTask -TaskName NetworkGuard).State -eq 'Running') {throw 'Old task did not stop'}
 }
 if ($PSScriptRoot -ne $root) {foreach ($f in $files) {Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination (Join-Path $root $f) -Force}}
 Write-NGJson $cfgFile $cfg
 $result=& $guard -Once | ConvertFrom-Json
 if ($result.State -eq 'CHECK_ERROR') {throw 'Installed dry-run failed'}
 $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $arguments='-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "'+$guard+'"'
 $action=New-ScheduledTaskAction -Execute $exe -Argument $arguments -WorkingDirectory $root
 $trigger=New-ScheduledTaskTrigger -AtLogOn -User $identity.Name
 $principal=New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Highest
 $settings=New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit ([timespan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
 Register-ScheduledTask -TaskName NetworkGuard -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'NetworkGuard: conservative network monitoring and limited recovery' -Force | Out-Null
 $startedAt=[datetime]::UtcNow
 if (-not $NoTray) {
  $trayArgs='-NoLogo -NoProfile -NonInteractive -STA -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "'+$trayFile+'"'
  $trayAction=New-ScheduledTaskAction -Execute $exe -Argument $trayArgs -WorkingDirectory $root
  $trayPrincipal=New-ScheduledTaskPrincipal -UserId $identity.Name -LogonType Interactive -RunLevel Limited
  Register-ScheduledTask -TaskName NetworkGuardTray -Action $trayAction -Trigger $trigger -Principal $trayPrincipal -Settings $settings -Description 'NetworkGuard desktop tray (non-elevated)' -Force | Out-Null
  if ($Start -or $trayWasRunning -or $wasRunning) {Start-ScheduledTask -TaskName NetworkGuardTray}
 } elseif ($oldTray) {Unregister-ScheduledTask -TaskName NetworkGuardTray -Confirm:$false}
 if ($Start -or $wasRunning) {Start-ScheduledTask -TaskName NetworkGuard}
 if($Start -or $wasRunning){
  $ready=$false
  for($i=0;$i -lt 60;$i++){
   try{
    $status=Read-NGJson (Join-Path $root 'status.json')
    $guardReady=$status -and $status.Version -eq $NGVersion -and $status.State -ne 'CHECK_ERROR' -and [datetimeoffset]::Parse($status.Time).UtcDateTime -ge $startedAt -and (Get-ScheduledTask -TaskName NetworkGuard).State -eq 'Running'
    $trayReady=$true
    if(-not $NoTray){
     $heartbeat=Read-NGJson (Join-Path $env:LOCALAPPDATA 'NetworkGuard\tray-status.json')
     $trayReady=$heartbeat -and $heartbeat.Version -eq $NGVersion -and $heartbeat.UI -eq 'WPF' -and $heartbeat.Shell -eq 'Integrated' -and [datetimeoffset]::Parse($heartbeat.Time).UtcDateTime -ge $startedAt -and (Get-ScheduledTask -TaskName NetworkGuardTray).State -eq 'Running'
    }
    if($guardReady -and $trayReady){$ready=$true;break}
   }catch{}
   Start-Sleep -Seconds 1
  }
  if(-not $ready){throw 'New watchdog or tray did not produce a fresh versioned heartbeat; rolling back'}
 }
 $result | ConvertTo-Json -Depth 6
 Get-ScheduledTask -TaskName 'NetworkGuard*' | Where-Object TaskName -in @('NetworkGuard','NetworkGuardTray') | Select TaskName,State
 if (Test-Path $backupRoot) {"Previous source/config backup: $backupRoot"}
} catch {
 $failure=$_
 foreach ($name in @('NetworkGuard','NetworkGuardTray')) {Stop-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue}
 foreach ($f in $existing) {Copy-Item -LiteralPath (Join-Path $backupRoot $f) -Destination (Join-Path $root $f) -Force}
 foreach ($f in (($files+@('config.json')) | Where-Object {$_ -notin $existing})) {Remove-Item -LiteralPath (Join-Path $root $f) -Force -ErrorAction SilentlyContinue}
 if ($oldXml) {Register-ScheduledTask -TaskName NetworkGuard -Xml $oldXml -Force | Out-Null}
 else {Unregister-ScheduledTask -TaskName NetworkGuard -Confirm:$false -ErrorAction SilentlyContinue}
 if ($oldTrayXml) {Register-ScheduledTask -TaskName NetworkGuardTray -Xml $oldTrayXml -Force | Out-Null}
 else {Unregister-ScheduledTask -TaskName NetworkGuardTray -Confirm:$false -ErrorAction SilentlyContinue}
 if ($wasRunning) {Start-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue}
 if ($trayWasRunning) {Start-ScheduledTask -TaskName NetworkGuardTray -ErrorAction SilentlyContinue}
 throw $failure
}
} finally {
 if($policyOwned){$policyMutex.ReleaseMutex()}
 $policyMutex.Dispose()
}
