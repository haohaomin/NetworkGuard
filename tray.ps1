[CmdletBinding()]
param([switch]$Settings,[switch]$Diagnostic,[switch]$UpdateCheck,[switch]$SelfTest,[string]$PreviewDirectory)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
. (Join-Path $root 'settings-lib.ps1')
. (Join-Path $root 'localization.ps1')
. (Join-Path $root 'wpf-ui.ps1')
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$configPath=Join-Path $root 'config.json'
$installed=Get-NGInstallRoot
$script:NGThemePreference=Read-NGTheme
$script:NGThemeEffective=Resolve-NGTheme $script:NGThemePreference
$script:lastNotice=$null;$script:lastGoogleNotice=$null;$script:lastNoticeAt=[datetime]::MinValue;$script:heartbeatAt=[datetime]::MinValue
$script:closing=$false
function Start-NGChild([string]$name,[string]$arguments='', [switch]$Elevated){
 $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $params='-NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "'+(Join-Path $root $name)+'" '+$arguments
 if($Elevated){Start-Process -FilePath $exe -ArgumentList $params -Verb RunAs -WindowStyle Hidden}
 else{Start-Process -FilePath $exe -ArgumentList $params -WindowStyle Hidden}
}
function Show-NGError([string]$message){
 [void][Windows.MessageBox]::Show($message,(Get-NGText AppTitle),[Windows.MessageBoxButton]::OK,[Windows.MessageBoxImage]::Warning)
}
function Invoke-NGUiAction([string]$kind){
 try{
  switch($kind){
   Settings {Start-NGChild 'tray.ps1' '-Settings' -Elevated}
   History {Start-NGChild 'report.ps1' '-Open'}
   Diagnostics {Start-NGChild 'tray.ps1' '-Diagnostic'}
   Updates {Start-NGChild 'tray.ps1' '-UpdateCheck'}
  }
 }catch{if($kind -eq 'Settings'){Show-NGError (Get-NGText ElevationFailed)}else{Show-NGError (Get-NGText ActionFailed)}}
}
function Get-NGDisplayState($s,[datetime]$now,[int]$interval=15){
 if(-not $s){return 'NO_STATUS'}
 try{
  $age=($now-[datetimeoffset]::Parse([string]$s.Time).UtcDateTime).TotalSeconds
  if($age -gt [math]::Max(180,$interval+120) -or $age -lt -60){return 'STALE'}
  if($s.State -notmatch '^[A-Z0-9_]+$'){return 'UNKNOWN'}
  return [string]$s.State
 }catch{return 'UNKNOWN'}
}
function Stop-NGTask([string]$name){
 $t=Get-ScheduledTask -TaskName $name -ErrorAction Stop
 if($t.State -eq 'Running'){Stop-ScheduledTask -TaskName $name -ErrorAction Stop}
 for($i=0;$i -lt 20;$i++){if((Get-ScheduledTask -TaskName $name -ErrorAction Stop).State -ne 'Running'){return};Start-Sleep -Milliseconds 500}
 throw 'Task did not stop'
}
function Save-NGSettingsForm($form){
 $ctx=$form.Tag;$next=$null
 try{
  $next=Get-NGSettingsValues $ctx
  if(($next.AllowDirectFallback -or $next.AllowTunRecovery) -and -not $next.AllowDirectDiagnostics){Show-NGError (Get-NGText NeedDirect);return}
  [void](Test-NGConfig $next)
 }catch{Show-NGError (Get-NGText ConfigInvalid);return}
 if($next.AllowDirectFallback -or $next.AllowTunRecovery -or $next.AllowClashServiceRestart -or $next.AllowApiDnsFlush){
  $answer=[Windows.MessageBox]::Show((Get-NGText RiskConfirm),(Get-NGText RiskConfirmTitle),'YesNo','Warning')
  if($answer -ne 'Yes'){return}
 }
 $names=@('NetworkGuard','NetworkGuardTray');$was=@{};$before=$null;$wrote=$false;$touched=$false
 try{
  if((Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash -ne $ctx.Hash){Show-NGError (Get-NGText ConfigChanged);return}
  $before=Read-NGJson $configPath
  foreach($n in $names){
   $task=Get-ScheduledTask -TaskName $n -ErrorAction Stop
   $file='guard.ps1';if($n -eq 'NetworkGuardTray'){$file='tray.ps1'}
   $id=[Security.Principal.WindowsIdentity]::GetCurrent()
   if($task.Principal.UserId -notin @($id.Name,$env:USERNAME,$id.User.Value) -or $task.Actions.WorkingDirectory -ne $installed -or $task.Actions.Arguments -notlike "*$(Join-Path $installed $file)*"){throw 'Unexpected task'}
   $was[$n]=$task.State -eq 'Running'
  }
  if(($before|ConvertTo-Json -Depth 8 -Compress) -eq ($next|ConvertTo-Json -Depth 8 -Compress)){$form.Close();return}
  $trial=Read-NGJson (Join-Path $root 'tun-state.json')
  if($trial -and $trial.Result -eq 'Pending'){throw 'TUN trial is pending'}
  $ctx.Save.IsEnabled=$false;$ctx.Save.Content=Get-NGText Apply;$form.UpdateLayout()
  $touched=$true
  Stop-NGTask NetworkGuard
  Write-NGJson $configPath $next;$wrote=$true
  if($was['NetworkGuard']){Start-ScheduledTask -TaskName NetworkGuard -ErrorAction Stop}
  Stop-NGTask NetworkGuardTray
  if($was['NetworkGuardTray']){Start-ScheduledTask -TaskName NetworkGuardTray -ErrorAction Stop}
  $form.Close()
 }catch{
  if($touched){
   if($wrote){
    try{Stop-NGTask NetworkGuard;Write-NGJson $configPath $before}catch{}
   }
   foreach($n in $names){if($was[$n]){Start-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue}}
  }
  $ctx.Save.IsEnabled=$true;$ctx.Save.Content=Get-NGText Save;Show-NGError (Get-NGText RestartFailed)
 }
}
function Start-NGToolProcess($form){
 $ctx=$form.Tag;$file='guard.ps1';$args='-Diagnose'
 if($ctx.Kind -eq 'Updates'){$file='update.ps1';$args='-IncludePreview'}
 $info=New-Object Diagnostics.ProcessStartInfo;$info.FileName=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $info.Arguments='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "'+(Join-Path $root $file)+'" '+$args
 $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
 $proc=New-Object Diagnostics.Process;$proc.StartInfo=$info
 [void]$proc.Start();$ctx.Process=$proc;$ctx.OutTask=$proc.StandardOutput.ReadToEndAsync();$ctx.ErrTask=$proc.StandardError.ReadToEndAsync()
 $timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(350);$timer.Tag=$form;$ctx.Timer=$timer
 $timer.Add_Tick({
  param($sender,$e)
  $form=$sender.Tag;$ctx=$form.Tag
  if(-not $ctx.Process.HasExited){return}
  $sender.Stop()
  try{
   $raw=$ctx.OutTask.GetAwaiter().GetResult();$null=$ctx.ErrTask.GetAwaiter().GetResult()
   if($ctx.Process.ExitCode -ne 0){throw 'Child process failed'}
   $result=$raw|ConvertFrom-Json;Set-NGToolResult $form $result $raw
  }catch{$ctx.Summary.Text=Get-NGText CheckFailed;Set-NGForeground $ctx.Summary Bad}
 })
 $timer.Start()
}
function Show-NGTool([string]$kind){
 $f=New-NGToolForm $kind
 $f.Add_ContentRendered({param($sender,$e)if(-not $sender.Tag.Process){try{Start-NGToolProcess $sender}catch{$sender.Tag.Summary.Text=Get-NGText CheckFailed}}})
 try{[void]$f.ShowDialog()}finally{
  $ctx=$f.Tag
  if($ctx.Timer){$ctx.Timer.Stop()}
  if($ctx.Process){try{if(-not $ctx.Process.HasExited){$ctx.Process.Kill()}}catch{};$ctx.Process.Dispose()}
 }
}
function New-NGIcon([string]$color){
 if(-not ('NetworkGuard.IconNative' -as [type])){
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace NetworkGuard { public static class IconNative { [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h); } }
'@
 }
 $bitmap=[Drawing.Bitmap]::new(32,32);$g=[Drawing.Graphics]::FromImage($bitmap);$g.SmoothingMode='AntiAlias'
 $hex='#147653';if($color -eq 'Warn'){$hex='#A35D10'}
 $brush=[Drawing.SolidBrush]::new([Drawing.ColorTranslator]::FromHtml($hex));$white=[Drawing.Pen]::new([Drawing.Color]::White,2.6);$white.StartCap='Round';$white.EndCap='Round';$white.LineJoin='Round'
 try{
  $g.Clear([Drawing.Color]::Transparent);$g.FillEllipse($brush,1,1,30,30)
  $points=[Drawing.Point[]]@([Drawing.Point]::new(8,7),[Drawing.Point]::new(16,4),[Drawing.Point]::new(24,7),[Drawing.Point]::new(23,17),[Drawing.Point]::new(16,24),[Drawing.Point]::new(9,17),[Drawing.Point]::new(8,7))
  $g.DrawLines($white,$points)
  if($color -eq 'Good'){$g.DrawLines($white,[Drawing.Point[]]@([Drawing.Point]::new(11,14),[Drawing.Point]::new(15,18),[Drawing.Point]::new(21,11)))}
  else{$g.DrawLine($white,16,10,16,16);$g.DrawLine($white,16,19,16,20)}
  $h=$bitmap.GetHicon();try{$temp=[Drawing.Icon]::FromHandle($h);return $temp.Clone()}finally{[void][NetworkGuard.IconNative]::DestroyIcon($h)}
 }finally{$white.Dispose();$brush.Dispose();$g.Dispose();$bitmap.Dispose()}
}
function Show-NGDashboard{
 if(-not $dashboard.IsVisible){$dashboard.Show()}
 if($dashboard.WindowState -eq 'Minimized'){$dashboard.WindowState='Normal'}
 [void]$dashboard.Activate();Update-NGTray
}
function Update-NGTray{
 try{
  $s=Read-NGJson (Join-Path $root 'status.json');$c=Read-NGJson $configPath
  $now=[datetime]::UtcNow;$interval=15;if($c){$interval=[int]$c.IntervalSec}
  $display=Get-NGDisplayState $s $now $interval
  $desired=Read-NGTheme;$effective=Resolve-NGTheme $desired
  if($desired -ne $script:NGThemePreference -or $effective -ne $script:NGThemeEffective){Set-NGUiTheme $desired $dashboard -NoSave}
  $googleKey='NotTested';$gp=Get-NGValue $s GoogleProbe
  if($gp -and $display -notin @('STALE','UNKNOWN','NO_STATUS')){$googleKey=$gp.Status}
  $caption='NetworkGuard: '+(Get-NGStateLabel $display);$tray.Text=$caption.Substring(0,[Math]::Min(63,$caption.Length))
  if($display -like 'HEALTHY_*' -and $googleKey -ne 'Fail'){$tray.Icon=$icons.Good}else{$tray.Icon=$icons.Warn}
  if($c -and $c.EnableNotifications -and ($now-$script:lastNoticeAt).TotalSeconds -ge 45){
   $message=''
   if($null -ne $script:lastNotice -and $script:lastNotice -ne $display){$message=(Get-NGText StateChanged) -f (Get-NGStateLabel $display)}
   elseif($null -ne $script:lastGoogleNotice -and $script:lastGoogleNotice -in @('Pass','Fail') -and $googleKey -in @('Pass','Fail') -and $script:lastGoogleNotice -ne $googleKey){$message=(Get-NGText GoogleChanged) -f (Get-NGText $googleKey)}
   if($message){$tray.BalloonTipTitle='NetworkGuard';$tray.BalloonTipText=$message;$tray.ShowBalloonTip(3500);$script:lastNoticeAt=$now}
  }
  $script:lastNotice=$display;$script:lastGoogleNotice=$googleKey
  if($dashboard.IsVisible){Update-NGDashboard $dashboard $s $c $display}
  if(($now-$script:heartbeatAt).TotalSeconds -ge 30){
   $dir=Join-Path $env:LOCALAPPDATA 'NetworkGuard';New-Item -ItemType Directory -Path $dir -Force|Out-Null
   Write-NGJson (Join-Path $dir 'tray-status.json') ([ordered]@{Version=$NGVersion;Time=$now.ToString('o');State=$display;Language=(Get-NGLanguage);Google=$googleKey;UI='WPF';Theme=$script:NGThemePreference;EffectiveTheme=$script:NGThemeEffective})
   $script:heartbeatAt=$now
  }
 }catch{
  $tray.Icon=$icons.Warn;$tray.Text='NetworkGuard: '+(Get-NGText Unknown)
  if($dashboard.IsVisible){Update-NGDashboard $dashboard $null $null 'UNKNOWN'}
 }
}
if($SelfTest){
 $sample=Read-NGJson (Join-Path $root 'config.example.json');[void](Test-NGConfig $sample)
 if(@(Compare-Object @($script:NGCatalog['en-US'].Keys|Sort-Object) @($script:NGCatalog['zh-CN'].Keys|Sort-Object)).Count -ne 0){throw 'Translation keys differ'}
 if((Resolve-NGTheme system $true -IgnoreHighContrast) -ne 'light' -or (Resolve-NGTheme system $false -IgnoreHighContrast) -ne 'dark' -or (Resolve-NGTheme dark $true -IgnoreHighContrast) -ne 'dark'){throw 'Theme resolution failed'}
 $now=[datetime]::UtcNow
 $status=[pscustomobject]@{Version=$NGVersion;State='HEALTHY_PROXY';Time=$now.ToString('o');Mode='SafeAuto';ProxyHttps=$true;DirectRouteHttps=$null;Dns=$null;GatewayPing=$null;LocalProxyPort=$true;ProxyPort=7890;TunConfigured=$false;TunTrialBlocked=$false;ConsecutiveFailures=0;Clash=[pscustomobject]@{GuiRunning=$true;CoreRunning=$true;ServiceStatus='Running'};Controller=[pscustomobject]@{State='UnavailableOrUnverified';TunEnabled=$null};GoogleProbe=[pscustomobject]@{Route='Proxy';Status='Pass';Success=$true;ElapsedMs=540;HttpCode='204';Failure='None';CheckedAt=$now.ToString('o')};SessionMetrics=[pscustomobject]@{Samples=157;HealthySamples=157;HealthySamplePercent=100;RecoveryAttempts=0}}
 foreach($lang in @('zh-CN','en-US')){
  Set-NGLanguage $lang;$sample.Language=$lang
  foreach($theme in @('light','dark')){
   $script:NGThemePreference=$theme;$script:NGThemeEffective=$theme
   $a=New-NGSettings $sample -Test;$b=New-NGDashboard;$d=New-NGToolForm Diagnostics;$u=New-NGToolForm Updates
   try{
    if($a.Tag.Checks.Count -ne 10 -or $a.Tag.Numbers.Count -ne 6 -or $b.Tag.Values.Count -ne 14 -or $a.Tag.Tabs.Items.Count -ne 3){throw 'WPF construction failed'}
    $next=Get-NGSettingsValues $a.Tag;[void](Test-NGConfig $next)
    if($next.Language -ne $lang -or $next.Mode -ne $sample.Mode){throw 'Settings mapping failed'}
    $box=$a.Tag.Numbers.IntervalSec.Box;$old=$box.Text;$box.Text='0';$rejected=$false
    try{[void](Get-NGSettingsValues $a.Tag)}catch{$rejected=$true};$box.Text=$old
    if(-not $rejected){throw 'Invalid numeric setting accepted'}
    Update-NGDashboard $b $status $sample 'HEALTHY_PROXY'
    if($b.Tag.Values.Dns.Text -ne (Get-NGText NotTested) -or $b.Tag.Google.Value.Text -notmatch '540' -or $b.Tag.Network.Value.Text -ne (Get-NGStateLabel 'HEALTHY_PROXY')){throw 'Localized dashboard failed'}
    if($b.Resources['Bg'].Color.ToString() -ne (Get-NGBrush $script:NGThemes[$theme].Bg).Color.ToString()){throw 'Theme resources failed'}
    $other='dark';if($theme -eq 'dark'){$other='light'}
    Set-NGThemeResources $b $other
    if($b.Resources['Bg'].Color.ToString() -ne (Get-NGBrush $script:NGThemes[$other].Bg).Color.ToString()){throw 'Live theme update failed'}
    Set-NGThemeResources $b $theme
    $mock=[pscustomobject]@{Health=$status;GatewayPing=$true;Controller=$status.Controller;ProxyProbes=@([pscustomobject]@{Target='https://www.google.com/generate_204';Route='Proxy';HttpCode='204';ElapsedMs=540;Failure='None';Success=$true});OrdinaryRouteProbes=@();DnsProbes=@()}
    Set-NGToolResult $d $mock '{}'
    if($d.Tag.RowCount -ne 1 -or -not $d.Tag.Copy.IsEnabled){throw 'Diagnostic view failed'}
    Set-NGToolResult $u ([pscustomobject]@{InstalledVersion=$NGVersion;LatestCompatibleTag=('v'+$NGVersion);UpdateAvailable=$false;Preview=$true;PackageAvailable=$true;ReleaseUrl=('https://github.com/haohaomin/NetworkGuard/releases/tag/v'+$NGVersion)}) '{}'
    if($u.Tag.RowCount -ne 4 -or -not $u.Tag.Open.IsEnabled){throw 'Update view failed'}
    if($PreviewDirectory){
     New-Item -ItemType Directory -Path $PreviewDirectory -Force|Out-Null
     Export-NGPreview $b (Join-Path $PreviewDirectory "dashboard-$lang-$theme.png")
     Export-NGPreview $a (Join-Path $PreviewDirectory "settings-$lang-$theme.png")
     Export-NGPreview $d (Join-Path $PreviewDirectory "diagnostic-$lang-$theme.png")
    }
    "PASS: WPF $lang / $theme dashboard, settings, diagnostic and update views"
   }finally{$a.Close();$b.Close();$d.Close();$u.Close()}
  }
 }
 if((Get-NGDisplayState ([pscustomobject]@{Time=$now.AddHours(-1).ToString('o');State='HEALTHY_PROXY'}) $now) -ne 'STALE'){throw 'Stale status failed'}
 $ico=New-NGIcon Good;$ico.Dispose()
 'PASS: system theme, live resource switching, translations, input validation, stale status and custom icon'
 return
}
if($root -ne $installed){throw 'Run the tray from the registered installed directory'}
$c=Read-NGJson $configPath;[void](Test-NGConfig $c);Set-NGLanguage $c.Language
if($Diagnostic){Show-NGTool Diagnostics;return}
if($UpdateCheck){Show-NGTool Updates;return}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if($Settings){
 if(-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){Show-NGError (Get-NGText RequiresElevation);return}
 $mx=New-Object Threading.Mutex($false,"Local\NetworkGuardSettings-$sid");$owned=$false
 try{try{$owned=$mx.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true};if(-not $owned){return};$f=New-NGSettings $c;[void]$f.ShowDialog()}
 finally{if($owned){$mx.ReleaseMutex()};$mx.Dispose()}
 return
}
$mutex=New-Object Threading.Mutex($false,"Local\NetworkGuardTray-$sid");$owned=$false
try{
 try{$owned=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
 if(-not $owned){return}
 $dashboard=New-NGDashboard
 $dashboard.Add_Closing({param($sender,$e)if(-not $script:closing){$e.Cancel=$true;$sender.Hide()}})
 $icons=@{Good=(New-NGIcon Good);Warn=(New-NGIcon Warn)}
 $tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=$icons.Good;$tray.Text='NetworkGuard';$tray.Visible=$true
 $menu=New-Object Windows.Forms.ContextMenuStrip
 $item=$menu.Items.Add((Get-NGText Dashboard));$item.Add_Click({Show-NGDashboard})
 foreach($kind in @('Settings','History','Diagnostics','Updates')){
  $item=$menu.Items.Add((Get-NGText $kind));$item.Tag=$kind;$item.Add_Click({param($sender,$e)Invoke-NGUiAction ([string]$sender.Tag)})
 }
 [void]$menu.Items.Add([Windows.Forms.ToolStripSeparator]::new())
 $item=$menu.Items.Add((Get-NGText ExitTray));$item.Add_Click({$script:closing=$true;[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown([Windows.Threading.DispatcherPriority]::Normal)})
 $tray.ContextMenuStrip=$menu;$tray.Add_DoubleClick({Show-NGDashboard})
 $timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromSeconds(5);$timer.Add_Tick({Update-NGTray})
 Update-NGTray;$timer.Start()
 try{[Windows.Threading.Dispatcher]::Run()}finally{$script:closing=$true;$timer.Stop();$tray.Visible=$false;$tray.Dispose();$menu.Dispose();$dashboard.Close();foreach($i in $icons.Values){$i.Dispose()}}
}finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
