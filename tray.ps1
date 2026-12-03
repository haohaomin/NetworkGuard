[CmdletBinding()]
param([switch]$Open,[switch]$Settings,[switch]$Diagnostic,[switch]$UpdateCheck,[switch]$SelfTest,[string]$PreviewDirectory)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
. (Join-Path $root 'settings-lib.ps1')
. (Join-Path $root 'policy-lib.ps1')
. (Join-Path $root 'preferences-lib.ps1')
. (Join-Path $root 'localization.ps1')
. (Join-Path $root 'wpf-ui.ps1')
. (Join-Path $root 'workbench.ps1')
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$configPath=Join-Path $root 'config.json'
$script:NGThemePreference=Read-NGPreference Theme 'system'
$script:NGThemeEffective=Resolve-NGTheme $script:NGThemePreference
$script:lastNotice=$null;$script:lastGoogleNotice=$null;$script:lastNoticeAt=[datetime]::MinValue;$script:heartbeatAt=[datetime]::MinValue
$script:ngApp=$null;$script:closing=$false
function Get-NGDisplayState($s,[datetime]$now,[int]$interval=15){
 if(-not $s){return 'NO_STATUS'}
 try{
  $age=($now-[datetimeoffset]::Parse([string]$s.Time).UtcDateTime).TotalSeconds
  if($age -gt [math]::Max(180,$interval+120) -or $age -lt -60){return 'STALE'}
  if($s.State -notmatch '^[A-Z0-9_]+$'){return 'UNKNOWN'}
  return [string]$s.State
 }catch{return 'UNKNOWN'}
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

function Show-NGWorkspace([string]$page=''){
 $a=$script:ngApp
 if(-not $a){return}
 if($page){Set-NGPage $a $page}
 if(-not $a.Window.IsVisible){$a.Window.Show()}
 if($a.Window.WindowState -eq 'Minimized'){$a.Window.WindowState='Normal'}
 [void]$a.Window.Activate()
 Update-NGTray
}
function Build-NGTrayMenu{
 $menu.Items.Clear()
 foreach($kind in @('Overview','Settings','History','Diagnostics','Updates')){
  $item=$menu.Items.Add((Get-NGText ('Shell'+$kind)));$item.Tag=$kind;$item.Add_Click({param($sender,$e)Show-NGWorkspace ([string]$sender.Tag)})
 }
 [void]$menu.Items.Add([Windows.Forms.ToolStripSeparator]::new())
 $item=$menu.Items.Add((Get-NGText ExitTray))
 $item.Add_Click({
  if($script:ngApp.ApplyJob){Show-NGWorkspace Settings;return}
  $script:closing=$true;[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown([Windows.Threading.DispatcherPriority]::Normal)
 })
}
function Update-NGTray{
 $a=$script:ngApp
 if(-not $a){return}
 try{
  $s=Read-NGJson (Join-Path $root 'status.json')
  $current=Read-NGConfigSnapshot $configPath;$c=$current.Config
  if(-not $a.ApplyJob -and -not $a.Pages.ContainsKey('Settings')){$a.Snapshot=$current}
  $now=[datetime]::UtcNow;$display=Get-NGDisplayState $s $now ([int]$c.IntervalSec)
  $desired=Read-NGPreference Theme 'system';$effective=Resolve-NGTheme $desired
  if($desired -ne $script:NGThemePreference -or $effective -ne $script:NGThemeEffective){
   $script:NGThemePreference=$desired;$script:NGThemeEffective=$effective;Set-NGThemeResources $a.Window $effective
   if($a.Pages.ContainsKey('Settings')){$a.Pages.Settings.Tag.Theme[$desired].IsChecked=$true}
  }
  $a.Notifications=Read-NGPreference Notifications $c.EnableNotifications
  $gp=Get-NGValue $s GoogleProbe;$googleKey='NotTested'
  if($gp -and $display -notin @('STALE','UNKNOWN','NO_STATUS')){$googleKey=$gp.Status}
  $caption='NetworkGuard: '+(Get-NGStateLabel $display);$tray.Text=$caption.Substring(0,[Math]::Min(63,$caption.Length))
  if($display -like 'HEALTHY_*' -and $googleKey -ne 'Fail'){$tray.Icon=$icons.Good}else{$tray.Icon=$icons.Warn}
  if($a.Notifications -and ($now-$script:lastNoticeAt).TotalSeconds -ge 45){
   $message=''
   if($null -ne $script:lastNotice -and $script:lastNotice -ne $display){$message=(Get-NGText StateChanged) -f (Get-NGStateLabel $display)}
   elseif($null -ne $script:lastGoogleNotice -and $script:lastGoogleNotice -in @('Pass','Fail') -and $googleKey -in @('Pass','Fail') -and $script:lastGoogleNotice -ne $googleKey){$message=(Get-NGText GoogleChanged) -f (Get-NGText $googleKey)}
   if($message){$tray.BalloonTipTitle='NetworkGuard';$tray.BalloonTipText=$message;$tray.ShowBalloonTip(3500);$script:lastNoticeAt=$now}
  }
  $script:lastNotice=$display;$script:lastGoogleNotice=$googleKey
  Update-NGWorkspaceHealth $a $s $display
  if(($now-$script:heartbeatAt).TotalSeconds -ge 30){
   $dir=Join-Path $env:LOCALAPPDATA 'NetworkGuard';New-Item -ItemType Directory -Path $dir -Force|Out-Null
   Write-NGJson (Join-Path $dir 'tray-status.json') ([ordered]@{Version=$NGVersion;Time=$now.ToString('o');State=$display;Language=(Get-NGLanguage);Google=$googleKey;UI='WPF';Shell='Integrated';Page=$a.Current;OpenWindow=$a.Window.IsVisible;Theme=$script:NGThemePreference;EffectiveTheme=$script:NGThemeEffective})
   $script:heartbeatAt=$now
  }
 }catch{
  $tray.Icon=$icons.Warn;$tray.Text='NetworkGuard: '+(Get-NGText Unknown)
  Update-NGWorkspaceHealth $a $null 'UNKNOWN'
 }
}
function Assert-NGUi($condition,[string]$message){if(-not $condition){throw $message}}
function New-NGTestStatus{
 $now=[datetime]::UtcNow
 return [pscustomobject]@{Version=$NGVersion;State='HEALTHY_PROXY';Time=$now.ToString('o');Mode='SafeAuto';ProxyHttps=$true;DirectRouteHttps=$null;Dns=$null;GatewayPing=$null;LocalProxyPort=$true;ProxyPort=7890;TunConfigured=$false;TunTrialBlocked=$false;ConsecutiveFailures=0;Clash=[pscustomobject]@{GuiRunning=$true;CoreRunning=$true;ServiceStatus='Running'};Controller=[pscustomobject]@{State='UnavailableOrUnverified';TunEnabled=$null};GoogleProbe=[pscustomobject]@{Route='Proxy';Status='Pass';Success=$true;ElapsedMs=540;HttpCode='204';Failure='None';CheckedAt=$now.ToString('o')};SessionMetrics=[pscustomobject]@{Samples=157;HealthySamples=157;HealthySamplePercent=100;RecoveryAttempts=0}}
}
function Invoke-NGUiTest{
 $snapshot=Read-NGConfigSnapshot (Join-Path $root 'config.example.json')
 $now=[datetime]::UtcNow;$status=New-NGTestStatus
 if(@(Compare-Object @($script:NGCatalog['en-US'].Keys|Sort-Object) @($script:NGCatalog['zh-CN'].Keys|Sort-Object)).Count -ne 0){throw 'Translation keys differ'}
 Assert-NGUi ((Resolve-NGTheme system $true -IgnoreHighContrast) -eq 'light' -and (Resolve-NGTheme system $false -IgnoreHighContrast) -eq 'dark') 'System theme resolution'
 $diagnostic=[pscustomobject]@{Health=$status;GatewayPing=$true;Controller=$status.Controller;ProxyProbes=@([pscustomobject]@{Target='https://www.google.com/generate_204';Route='Proxy';HttpCode='204';ElapsedMs=540;Failure='None';Success=$true},[pscustomobject]@{Target='https://www.baidu.com/';Route='Proxy';HttpCode='200';ElapsedMs=210;Failure='None';Success=$true});OrdinaryRouteProbes=@();DnsProbes=@([pscustomobject]@{Name='www.google.com';Success=$true})}
 $history=[pscustomobject]@{SampleCount=157;HealthySamples=156;HealthySamplePercent=99.36;RecoveryEvents=0;Daily=@([pscustomobject]@{Date='2026-12-02';Samples=100;HealthySamplePercent=99},[pscustomobject]@{Date='2026-12-03';Samples=57;HealthySamplePercent=100});RecentEvents=@([pscustomobject]@{Time=$now.ToString('o');Type='Transition';Code='HEALTHY_PROXY'})}
 $updates=[pscustomobject]@{InstalledVersion=$NGVersion;LatestCompatibleTag=('v'+$NGVersion);UpdateAvailable=$false;Preview=$true;PackageAvailable=$true;ReleaseUrl=('https://github.com/haohaomin/NetworkGuard/releases/tag/v'+$NGVersion)}
 foreach($lang in @('zh-CN','en-US')){
  foreach($theme in @('light','dark')){
   $script:NGThemePreference=$theme;$script:NGThemeEffective=$theme
   $a=New-NGWorkbench $snapshot -Test
   try{
    $a.PreferenceLanguage=$lang;Set-NGLanguage $lang;Build-NGWorkspace $a
    Set-NGThemeResources $a.Window $theme
    $a.Results['Diagnostics']=[pscustomobject]@{Data=$diagnostic;Raw='{}';Days=30}
    $a.Results['History']=[pscustomobject]@{Data=$history;Raw='{}';Days=30}
    $a.Results['Updates']=[pscustomobject]@{Data=$updates;Raw='{}';Days=30}
    Update-NGWorkspaceHealth $a $status 'HEALTHY_PROXY'
    $window=$a.Window
    foreach($page in @('Overview','Settings','History','Diagnostics','Updates')){
     $a.Nav[$page].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
     Assert-NGUi ($a.Current -eq $page -and [object]::ReferenceEquals($window,$a.Window) -and [object]::ReferenceEquals($a.PageHost.Content,$a.Pages[$page].Content)) "Navigation failed: $page"
     if($PreviewDirectory){
      New-Item -ItemType Directory -Path $PreviewDirectory -Force|Out-Null
      Export-NGPreview $window (Join-Path $PreviewDirectory "$page-$lang-$theme.png")
     }
    }
    Assert-NGUi ($a.TestApplyRequests -eq 0 -and $a.TestToolRequests -eq 0) 'Navigation launched an operation'
    Assert-NGUi ($a.Pages.Overview.Tag.Values.Dns.Text -eq (Get-NGText NotTested) -and $a.Pages.Overview.Tag.Google.Value.Text -match '540') 'Overview rendering'
    Assert-NGUi ($a.Pages.History.Tag.Trend.Children.Count -eq 2 -and $a.Pages.History.Tag.Events.Children.Count -eq 1) 'History page rendering'
    Assert-NGUi ($a.Pages.Diagnostics.Tag.RowCount -eq 3 -and $a.Pages.Updates.Tag.RowCount -eq 4) 'Tool page rendering'
    Set-NGPage $a Settings;$ctx=$a.Pages.Settings.Tag
    Assert-NGUi ($ctx.Tabs.Items.Count -eq 4 -and $ctx.Checks.Count -eq 9 -and $ctx.Numbers.Count -eq 6 -and -not $ctx.Save.IsEnabled) 'Settings no-op state'
    Start-NGPolicyApply $a;Assert-NGUi ($a.TestApplyRequests -eq 0) 'Unchanged settings asked for elevation'
    $ctx.Numbers.IntervalSec.Box.Text='0';Update-NGSettingsState $a;Assert-NGUi (-not $ctx.Save.IsEnabled) 'Invalid number accepted'
    $ctx.Numbers.IntervalSec.Box.Text='20';Update-NGSettingsState $a;Assert-NGUi ($ctx.Save.IsEnabled -and $ctx.Risk.Visibility -eq 'Collapsed') 'Ordinary policy change'
    # Switching personal preferences must preserve the staged policy and never call the policy writer.
    $other='en-US';if($lang -eq 'en-US'){$other='zh-CN'}
    Set-NGPersonalLanguage $a $other;$ctx=$a.Pages.Settings.Tag
    Assert-NGUi ($a.Current -eq 'Settings' -and $ctx.Numbers.IntervalSec.Box.Text -eq '20' -and $a.TestApplyRequests -eq 0) 'Language lost unsaved draft or requested elevation'
    Set-NGPersonalTheme $a dark;Set-NGPersonalNotifications $a $false
    Assert-NGUi ($a.TestPreferences.Theme -eq 'dark' -and -not $a.TestPreferences.Notifications -and $a.TestApplyRequests -eq 0) 'Preference requested elevation'
    $ctx.Checks.AllowDirectDiagnostics.IsChecked=$true;$ctx.Checks.AllowDirectFallback.IsChecked=$true
    Update-NGSettingsState $a;Assert-NGUi ($ctx.Risk.Visibility -eq 'Visible' -and -not $ctx.Save.IsEnabled) 'New risk acknowledgement missing'
    $ctx.Risk.IsChecked=$true;Update-NGSettingsState $a
    Assert-NGUi ($ctx.Save.IsEnabled) 'Acknowledged policy cannot be applied'
    Start-NGPolicyApply $a;Assert-NGUi ($a.TestApplyRequests -eq 1) 'Apply boundary did not issue one request'
    "PASS: integrated five-page navigation, $lang / $theme, draft retention, no-op and personal preferences without elevation, one explicit policy request"
   }finally{$a.Window.Close()}
  }
 }
 Assert-NGUi ((Get-NGDisplayState ([pscustomobject]@{Time=$now.AddHours(-1).ToString('o');State='HEALTHY_PROXY'}) $now) -eq 'STALE') 'Stale status failed'
 $ico=New-NGIcon Good;$ico.Dispose()
 'PASS: single-window workbench and localized theme render tests'
}
if($SelfTest){Invoke-NGUiTest;return}
$installed=Get-NGInstallRoot
if($root -ne $installed){throw 'Run the tray from the registered installed directory'}
$snapshot=Read-NGConfigSnapshot $configPath
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$requested=''
if($Open){$requested='Overview'};if($Settings){$requested='Settings'};if($Diagnostic){$requested='Diagnostics'};if($UpdateCheck){$requested='Updates'}
$mutex=New-Object Threading.Mutex($false,"Local\NetworkGuardTray-$sid");$owned=$false;$signals=@{}
try{
 try{$owned=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
 if(-not $owned){
  if($requested){
   for($i=0;$i -lt 10;$i++){
    try{$event=[Threading.EventWaitHandle]::OpenExisting("Local\NetworkGuardOpen-$sid-$requested");try{[void]$event.Set()}finally{$event.Dispose()};break}catch{Start-Sleep -Milliseconds 200}
   }
  }
  return
 }
 foreach($page in @('Overview','Settings','History','Diagnostics','Updates')){
  $signals[$page]=New-Object Threading.EventWaitHandle($false,[Threading.EventResetMode]::AutoReset,"Local\NetworkGuardOpen-$sid-$page")
 }
 $script:ngApp=New-NGWorkbench $snapshot
 $app=$script:ngApp
 $app.Window.Add_Closing({param($sender,$e)if(-not $script:closing){$e.Cancel=$true;$sender.Hide()}})
 $icons=@{Good=(New-NGIcon Good);Warn=(New-NGIcon Warn)}
 $tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=$icons.Good;$tray.Text='NetworkGuard';$tray.Visible=$true
 $menu=New-Object Windows.Forms.ContextMenuStrip
 $app.MenuChanged={Build-NGTrayMenu}
 Build-NGTrayMenu
 $tray.ContextMenuStrip=$menu;$tray.Add_DoubleClick({Show-NGWorkspace})
 $timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromSeconds(5);$timer.Add_Tick({Update-NGTray})
 $jobsTimer=New-Object Windows.Threading.DispatcherTimer;$jobsTimer.Interval=[timespan]::FromMilliseconds(350)
 $jobsTimer.Add_Tick({
  try{
   foreach($page in $signals.Keys){if($signals[$page].WaitOne(0)){Show-NGWorkspace $page}}
   Complete-NGToolJobs $script:ngApp;Complete-NGPolicyApply $script:ngApp
  }catch{}
 })
 Update-NGTray;$timer.Start();$jobsTimer.Start()
 if($requested){Show-NGWorkspace $requested}
 try{[Windows.Threading.Dispatcher]::Run()}
 finally{
  $script:closing=$true;$timer.Stop();$jobsTimer.Stop();Stop-NGToolJobs $app
  if($app.ApplyJob){$app.ApplyJob.Dispose()}
  $tray.Visible=$false;$tray.Dispose();$menu.Dispose();$app.Window.Close()
  foreach($icon in $icons.Values){$icon.Dispose()}
 }
}finally{
 foreach($event in $signals.Values){$event.Dispose()}
 if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()
}
