[CmdletBinding()]
param([string]$ExpectedHash,[string]$Payload,[switch]$RiskAcknowledged,[switch]$SelfTest)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'settings-lib.ps1')
. (Join-Path $PSScriptRoot 'policy-lib.ps1')
if($SelfTest){
 $cfg=Read-NGJson (Join-Path $PSScriptRoot 'config.example.json')
 $policy=Get-NGPolicy $cfg
 if(@(Get-NGPolicyChanges $cfg (Merge-NGPolicy $cfg $policy)).Count -ne 0){throw 'Unchanged policy differs'}
 $policy.IntervalSec=30;$next=Merge-NGPolicy $cfg $policy
 if(@(Get-NGPolicyChanges $cfg $next).Count -ne 1 -or $next.Language -ne $cfg.Language){throw 'Policy merge failed'}
 $policy|Add-Member NoteProperty Command 'not permitted'
 $blocked=$false;try{[void](Merge-NGPolicy $cfg $policy)}catch{$blocked=$true}
 if(-not $blocked){throw 'Unexpected field allowed'}
 $dir=Join-Path ([IO.Path]::GetTempPath()) ('NG-policy-test-'+[guid]::NewGuid().ToString('N'))
 New-Item -ItemType Directory -Path $dir|Out-Null
 try{
  $path=Join-Path $dir 'config.json'
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'config.example.json') -Destination $path
  $before=Read-NGConfigSnapshot $path
  $p=Get-NGPolicy $before.Config;$p.HistoryIntervalSec=61
  $next=Merge-NGPolicy $before.Config $p
  $bytes=New-NGPolicyBytes $next
  Write-NGConfigBytes $path $bytes
  $after=Read-NGConfigSnapshot $path
  if($after.Hash -ne (Get-NGHashBytes $bytes) -or $after.Config.HistoryIntervalSec -ne 61){throw 'Atomic policy replacement failed'}
  Write-NGConfigBytes $path $before.Bytes
  if((Read-NGConfigSnapshot $path).Hash -ne $before.Hash){throw 'Exact rollback failed'}
  $p=Get-NGPolicy $before.Config;$p.AllowDirectDiagnostics=$true;$p.AllowDirectFallback=$true
  $risk=Merge-NGPolicy $before.Config $p
  if(@(Get-NGNewRisks $before.Config $risk).Count -ne 1 -or @(Get-NGNewRisks $risk $risk).Count -ne 0){throw 'New-risk identification failed'}
  $p.IntervalSec='bad';$blocked=$false
  try{[void](Merge-NGPolicy $before.Config $p)}catch{$blocked=$true}
  if(-not $blocked){throw 'Invalid policy field accepted'}
 }finally{Remove-Item -LiteralPath $dir -Recurse -Force}
 'PASS: restricted policy request, no-op detection and preservation of nonpolicy fields';return
}
# This is the only elevated settings entry point. No arbitrary commands, paths or URLs.
# Exit 0 = applied, 3 = saved for next start, 10 = stale, 11 = invalid,
# 12 = declined risk acknowledgement, 13 = busy/unsafe, 14 = reverted/uncertain, 15 = failure.
$exitCode=15;$mx=$null;$owned=$false;$written=$false;$revision='';$before=$null;$path=''
try{
 $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
 if(-not ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){exit 15}
 $root=Get-NGInstallRoot
 if($root -ne $PSScriptRoot){exit 15}
 if($ExpectedHash -notmatch '^[0-9a-fA-F]{64}$' -or $Payload.Length -lt 1 -or $Payload.Length -gt 8192 -or $Payload -notmatch '^[A-Za-z0-9+/]+={0,2}$'){exit 11}
 try{
  $raw=[Text.UTF8Encoding]::new($false,$true).GetString([Convert]::FromBase64String($Payload))
  $request=$raw|ConvertFrom-Json
 }catch{exit 11}
 $mx=Get-NGPolicyMutex
 try{$owned=$mx.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
 if(-not $owned){exit 13}
 $path=Join-Path $root 'config.json'
 $before=Read-NGConfigSnapshot $path
 if($before.Hash -ine $ExpectedHash){exit 10}
 try{$next=Merge-NGPolicy $before.Config $request}catch{exit 11}
 if(@(Get-NGPolicyChanges $before.Config $next).Count -eq 0){exit 0}
 if(@(Get-NGNewRisks $before.Config $next).Count -gt 0 -and -not $RiskAcknowledged){exit 12}
 $task=Get-ScheduledTask -TaskName NetworkGuard -TaskPath '\' -ErrorAction Stop
 $expectedExe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $expectedArgs='-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "'+(Join-Path $root 'guard.ps1')+'"'
 if($task.Principal.UserId -notin @($identity.Name,$env:USERNAME,$identity.User.Value) -or $task.Principal.RunLevel -ne 'Highest' -or $task.Principal.LogonType -ne 'Interactive' -or @($task.Actions).Count -ne 1 -or $task.Actions.Execute -ne $expectedExe -or $task.Actions.WorkingDirectory -ne $root -or $task.Actions.Arguments -ne $expectedArgs){exit 15}
 $trial=Read-NGJson (Join-Path $root 'tun-state.json')
 if($trial -and $trial.Result -eq 'Pending'){exit 13}
 # No task restart. The running guard consumes a validated revision only at a cycle boundary.
 $bytes=New-NGPolicyBytes $next
 $revision=Get-NGHashBytes $bytes
 $writtenAt=[datetime]::UtcNow
 Write-NGConfigBytes $path $bytes
 $written=$true
 if($task.State -ne 'Running'){exit 3}
 $deadline=[datetime]::UtcNow.AddSeconds(100)
 while([datetime]::UtcNow -lt $deadline){
  try{
   $ack=Read-NGJson (Join-Path $root 'config-ack.json')
   if($ack -and $ack.Version -eq $NGVersion -and $ack.Revision -eq $revision -and [datetimeoffset]::Parse($ack.Time).UtcDateTime -ge $writtenAt){exit 0}
  }catch{}
  if((Get-ScheduledTask -TaskName NetworkGuard -TaskPath '\').State -ne 'Running'){break}
  Start-Sleep -Milliseconds 500
 }
 # Restore only our own revision; never overwrite a concurrent external edit.
 if((Read-NGConfigSnapshot $path).Hash -eq $revision){Write-NGConfigBytes $path $before.Bytes}
 $written=$false
 $exitCode=14
}catch{
 $exitCode=15
 if($written){
  try{
   if((Read-NGConfigSnapshot $path).Hash -eq $revision){Write-NGConfigBytes $path $before.Bytes}
   $exitCode=14
  }catch{$exitCode=15}
 }
}
finally{if($owned){$mx.ReleaseMutex()};if($mx){$mx.Dispose()}}
exit $exitCode
