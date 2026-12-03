[CmdletBinding()]
param([switch]$Settings,[switch]$SelfTest)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'settings-lib.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$root=$PSScriptRoot
$installed=Join-Path $env:ProgramFiles 'NetworkGuard'
$configPath=Join-Path $root 'config.json'
$script:lastNotice=$null
$script:heartbeatAt=[datetime]::MinValue
function Start-NGChild([string]$name,[string]$arguments='', [switch]$Elevated,[switch]$Console) {
 $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $params='-NoProfile -ExecutionPolicy RemoteSigned '
 if ($Console) {$params+='-NoExit '}
 $params+='-File "'+(Join-Path $root $name)+'" '+$arguments
 if ($Elevated) {Start-Process -FilePath $exe -ArgumentList $params -Verb RunAs -WindowStyle Hidden}
 elseif ($Console) {Start-Process -FilePath $exe -ArgumentList $params}
 else {Start-Process -FilePath $exe -ArgumentList $params -WindowStyle Hidden}
}
function Show-NGError([string]$message) {
 [void][Windows.Forms.MessageBox]::Show($message,'NetworkGuard','OK','Warning')
}
function New-NGButton([string]$label,[scriptblock]$handler) {
 $b=New-Object Windows.Forms.Button;$b.Text=$label;$b.AutoSize=$true;$b.Height=32
 $b.Add_Click($handler);return $b
}
function New-NGSettings($c,[switch]$Test) {
 $form=New-Object Windows.Forms.Form
 $form.Text="NetworkGuard settings | $NGVersion";$form.Size=New-Object Drawing.Size(660,650)
 $form.MinimumSize=New-Object Drawing.Size(600,560);$form.StartPosition='CenterScreen'
 $panel=New-Object Windows.Forms.FlowLayoutPanel;$panel.Dock='Fill';$panel.FlowDirection='TopDown';$panel.WrapContents=$false;$panel.AutoScroll=$true;$panel.Padding=New-Object Windows.Forms.Padding(18)
 $form.Controls.Add($panel)
 $heading=New-Object Windows.Forms.Label;$heading.Text='Recovery and monitoring';$heading.Font=New-Object Drawing.Font('Segoe UI',14,[Drawing.FontStyle]::Bold);$heading.AutoSize=$true;$panel.Controls.Add($heading)
 $desc=New-Object Windows.Forms.Label;$desc.Text='Settings apply after watchdog restart. Risky actions are opt-in.';$desc.AutoSize=$true;$panel.Controls.Add($desc)
 $mode=New-Object Windows.Forms.ComboBox;$mode.DropDownStyle='DropDownList';$mode.Items.AddRange(@('Monitor','SafeAuto'));$mode.SelectedItem=$c.Mode;$mode.Width=240
 $panel.Controls.Add($mode)
 $checks=@{}
 $fields=[ordered]@{
  AutoFlushDns='Clear Windows DNS cache on repeated suspected DNS failure'
  AllowClashServiceStart='Start a stopped, verified Clash service'
  AllowClashServiceRestart='Allow restarting a running Clash service (risk)'
  AllowDirectDiagnostics='Allow ordinary-route HTTPS diagnostic probes'
  AllowDirectFallback='Allow temporary direct system traffic (privacy risk)'
  AllowApiDnsFlush='Allow authenticated Mihomo DNS cache flush'
  AllowTunRecovery='Allow temporary TUN disable / rollback trial (privacy risk)'
  EnableHistory='Keep local bounded network history'
  EnableNotifications='Show tray notifications on state changes'
 }
 foreach ($key in $fields.Keys) {
  $cb=New-Object Windows.Forms.CheckBox;$cb.Text=$fields[$key];$cb.AutoSize=$true;$cb.Checked=[bool]$c.$key
  $checks[$key]=$cb;$panel.Controls.Add($cb)
 }
 $numbers=@{};$bounds=[ordered]@{IntervalSec=@(15,300);FailThreshold=@(3,20);CooldownSec=@(60,3600);HistoryIntervalSec=@(60,3600)}
 foreach ($key in $bounds.Keys) {
  $line=New-Object Windows.Forms.FlowLayoutPanel;$line.AutoSize=$true
  $lab=New-Object Windows.Forms.Label;$lab.Text=$key;$lab.Width=200;$lab.TextAlign='MiddleLeft';$line.Controls.Add($lab)
  $n=New-Object Windows.Forms.NumericUpDown;$n.Minimum=$bounds[$key][0];$n.Maximum=$bounds[$key][1];$n.Value=$c.$key;$n.Width=100;$line.Controls.Add($n);$numbers[$key]=$n;$panel.Controls.Add($line)
 }
 $buttons=New-Object Windows.Forms.FlowLayoutPanel;$buttons.AutoSize=$true
 $save=New-Object Windows.Forms.Button;$save.Text='Save and restart';$save.AutoSize=$true
 $cancel=New-Object Windows.Forms.Button;$cancel.Text='Cancel';$cancel.AutoSize=$true;$cancel.DialogResult='Cancel'
 $buttons.Controls.Add($save);$buttons.Controls.Add($cancel);$panel.Controls.Add($buttons);$form.CancelButton=$cancel
 $form.Tag=[pscustomobject]@{Config=$c;Mode=$mode;Checks=$checks;Numbers=$numbers;Save=$save}
 if (-not $Test) {
  $save.Add_Click({
   param($sender,$e)
   $form=$sender.FindForm()
   try {
    $ctx=$form.Tag;$next=($ctx.Config | ConvertTo-Json -Depth 8 | ConvertFrom-Json)
    $next.Mode=[string]$ctx.Mode.SelectedItem
    foreach ($k in $ctx.Checks.Keys) {$next.$k=[bool]$ctx.Checks[$k].Checked}
    foreach ($k in $ctx.Numbers.Keys) {$next.$k=[int]$ctx.Numbers[$k].Value}
    [void](Test-NGConfig $next)
    if ($next.AllowDirectFallback -or $next.AllowTunRecovery -or $next.AllowClashServiceRestart) {
     $answer=[Windows.Forms.MessageBox]::Show('These options can interrupt networking or expose direct traffic. NetworkGuard is not a kill switch. Enable these recovery options?','Confirm recovery risks','YesNo','Warning')
     if ($answer -ne 'Yes') {return}
    }
    $before=Read-NGJson $configPath
    $task=Get-ScheduledTask -TaskName NetworkGuard -ErrorAction Stop
    if ($task.Actions.Arguments -notlike "*$(Join-Path $installed 'guard.ps1')*") {throw 'Unexpected scheduled task'}
    Write-NGJson $configPath $next
    try {
     if ($task.State -eq 'Running') {Stop-ScheduledTask -TaskName NetworkGuard -ErrorAction Stop}
     for ($i=0;$i -lt 10;$i++) {if ((Get-ScheduledTask -TaskName NetworkGuard).State -ne 'Running') {break};Start-Sleep -Milliseconds 500}
     if ((Get-ScheduledTask -TaskName NetworkGuard).State -eq 'Running') {throw 'Watchdog did not stop'}
     Start-ScheduledTask -TaskName NetworkGuard -ErrorAction Stop
    } catch {
     Write-NGJson $configPath $before;Start-ScheduledTask -TaskName NetworkGuard -ErrorAction SilentlyContinue
     throw 'Could not restart watchdog. Previous configuration restored.'
    }
    $form.DialogResult='OK';$form.Close()
   } catch {Show-NGError $_.Exception.Message}
  })
 }
 return $form
}
function New-NGDashboard {
 $f=New-Object Windows.Forms.Form;$f.Text="NetworkGuard | $NGVersion";$f.Size=New-Object Drawing.Size(690,500);$f.MinimumSize=New-Object Drawing.Size(550,380);$f.StartPosition='CenterScreen'
 $body=New-Object Windows.Forms.TableLayoutPanel;$body.Dock='Fill';$body.Padding=New-Object Windows.Forms.Padding(16);$body.RowCount=3;$body.ColumnCount=1
 [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
 [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
 [void]$body.RowStyles.Add((New-Object Windows.Forms.RowStyle('AutoSize')))
 $headline=New-Object Windows.Forms.Label;$headline.Text='Waiting for watchdog status';$headline.Font=New-Object Drawing.Font('Segoe UI',17,[Drawing.FontStyle]::Bold);$headline.AutoSize=$true;$body.Controls.Add($headline,0,0)
 $details=New-Object Windows.Forms.TextBox;$details.Multiline=$true;$details.ReadOnly=$true;$details.ScrollBars='Vertical';$details.Dock='Fill';$details.Font=New-Object Drawing.Font('Segoe UI',11);$details.BackColor=[Drawing.Color]::White
 $body.Controls.Add($details,0,1)
 $actions=New-Object Windows.Forms.FlowLayoutPanel;$actions.AutoSize=$true;$actions.Dock='Fill'
 $actions.Controls.Add((New-NGButton 'Settings' {try {Start-NGChild 'tray.ps1' '-Settings' -Elevated} catch {Show-NGError 'Settings elevation cancelled or failed.'}}))
 $actions.Controls.Add((New-NGButton 'History report' {Start-NGChild 'report.ps1' '-Open'}))
 $actions.Controls.Add((New-NGButton 'Diagnostics' {Start-NGChild 'guard.ps1' '-Diagnose' -Console}))
 $actions.Controls.Add((New-NGButton 'Check updates' {Start-NGChild 'update.ps1' '-IncludePreview' -Console}))
 $body.Controls.Add($actions,0,2);$f.Controls.Add($body)
 $f.Tag=[pscustomobject]@{Headline=$headline;Details=$details}
 return $f
}
function Get-NGDisplayState($s,[datetime]$now,[int]$interval=15) {
 if (-not $s) {return 'NO_STATUS'}
 try {
  $age=($now-[datetimeoffset]::Parse([string]$s.Time).UtcDateTime).TotalSeconds
  if ($age -gt [math]::Max(180,$interval+120) -or $age -lt -60) {return 'STALE'}
  if ($s.State -notmatch '^[A-Z0-9_]+$') {return 'UNKNOWN'}
  return [string]$s.State
 } catch {return 'UNKNOWN'}
}
function Update-NGTray {
 try {
  $s=Read-NGJson (Join-Path $root 'status.json');$c=Read-NGJson $configPath
  $now=[datetime]::UtcNow;$interval=15;if ($c) {$interval=[int]$c.IntervalSec}
  $display=Get-NGDisplayState $s $now $interval
  $tray.Text=("NetworkGuard: "+$display).Substring(0,[Math]::Min(63,("NetworkGuard: "+$display).Length))
  if ($display -like 'HEALTHY_*') {$tray.Icon=[Drawing.SystemIcons]::Information;$dashboard.Tag.Headline.ForeColor=[Drawing.Color]::ForestGreen}
  else {$tray.Icon=[Drawing.SystemIcons]::Warning;$dashboard.Tag.Headline.ForeColor=[Drawing.Color]::DarkOrange}
  if ($null -ne $script:lastNotice -and $script:lastNotice -ne $display -and $c -and $c.EnableNotifications) {
   $tray.BalloonTipTitle='NetworkGuard';$tray.BalloonTipText="Network state: $display";$tray.ShowBalloonTip(3500)
  }
  $script:lastNotice=$display
  $dashboard.Tag.Headline.Text=$display
  if ($s) {
   $m=$s.SessionMetrics;$cl=$s.Clash;$api=$s.Controller
   $lines=@("Mode: $($s.Mode)   Version: $($s.Version)","Last check: $($s.Time)","Consecutive failures: $($s.ConsecutiveFailures)","Proxy HTTPS: $($s.ProxyHttps)   DNS: $($s.Dns)","Clash GUI/core: $($cl.GuiRunning)/$($cl.CoreRunning)   Service: $($cl.ServiceStatus)","Controller: $($api.State)   Runtime TUN: $($api.TunEnabled)","Session samples: $($m.Samples)   Healthy: $($m.HealthySamplePercent)%","Recovery attempts: $($m.RecoveryAttempts)","TUN trial blocked: $($s.TunTrialBlocked)","","History is local; sample percentage is not uptime.")
   $dashboard.Tag.Details.Text=$lines -join [Environment]::NewLine
  } else {$dashboard.Tag.Details.Text='No current status file. Start or inspect the NetworkGuard task.'}
  if (($now-$script:heartbeatAt).TotalSeconds -ge 30) {
   $dir=Join-Path $env:LOCALAPPDATA 'NetworkGuard'
   New-Item -ItemType Directory -Path $dir -Force | Out-Null
   Write-NGJson (Join-Path $dir 'tray-status.json') ([ordered]@{Version=$NGVersion;Time=$now.ToString('o');State=$display})
   $script:heartbeatAt=$now
  }
 } catch {
  $tray.Icon=[Drawing.SystemIcons]::Warning;$tray.Text='NetworkGuard: status unavailable'
  $dashboard.Tag.Headline.Text='Status unavailable';$dashboard.Tag.Details.Text='Unable to read local watchdog status.'
 }
}
if ($SelfTest) {
 $sample=Read-NGJson (Join-Path $root 'config.example.json');[void](Test-NGConfig $sample)
 $a=New-NGSettings $sample -Test;$b=New-NGDashboard
 try {
  if ($a.Tag.Checks.Count -ne 9 -or $a.Tag.Numbers.Count -ne 4 -or -not $b.Tag.Details) {throw 'UI construction failed'}
  $now=[datetime]::UtcNow
  if ((Get-NGDisplayState ([pscustomobject]@{Time=$now.ToString('o');State='HEALTHY_PROXY'}) $now) -ne 'HEALTHY_PROXY') {throw 'Fresh status failed'}
  if ((Get-NGDisplayState ([pscustomobject]@{Time=$now.AddHours(-1).ToString('o');State='HEALTHY_PROXY'}) $now) -ne 'STALE') {throw 'Stale status failed'}
  'PASS: dashboard, 9 setting toggles, 4 numeric settings and stale-state detection'
 } finally {$a.Dispose();$b.Dispose()}
 return
}
if ($root -ne $installed) {throw 'Run the tray from the installed Program Files directory'}
if ($Settings) {
 if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {throw 'Settings need administrator privileges'}
 $c=Read-NGJson $configPath;[void](Test-NGConfig $c)
 $f=New-NGSettings $c
 try {[void]$f.ShowDialog()} finally {$f.Dispose()}
 return
}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$mutex=New-Object Threading.Mutex($false,"Local\NetworkGuardTray-$sid");$owned=$false
try {
 try {$owned=$mutex.WaitOne(0)} catch [Threading.AbandonedMutexException] {$owned=$true}
 if (-not $owned) {return}
 $dashboard=New-NGDashboard
 $dashboard.Add_FormClosing({param($sender,$e)if ($e.CloseReason -eq 'UserClosing') {$e.Cancel=$true;$sender.Hide()}})
 $tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=[Drawing.SystemIcons]::Information;$tray.Text='NetworkGuard';$tray.Visible=$true
 $menu=New-Object Windows.Forms.ContextMenuStrip
 $open=$menu.Items.Add('Open dashboard');$open.Add_Click({$dashboard.Show();$dashboard.Activate();Update-NGTray})
 $item=$menu.Items.Add('Settings');$item.Add_Click({try {Start-NGChild 'tray.ps1' '-Settings' -Elevated} catch {Show-NGError 'Settings elevation cancelled or failed.'}})
 $item=$menu.Items.Add('History report');$item.Add_Click({Start-NGChild 'report.ps1' '-Open'})
 $item=$menu.Items.Add('Diagnostics');$item.Add_Click({Start-NGChild 'guard.ps1' '-Diagnose' -Console})
 $item=$menu.Items.Add('Check updates');$item.Add_Click({Start-NGChild 'update.ps1' '-IncludePreview' -Console})
 $item=$menu.Items.Add('Exit tray (watchdog stays active)');$item.Add_Click({[Windows.Forms.Application]::ExitThread()})
 $tray.ContextMenuStrip=$menu;$tray.Add_DoubleClick({$dashboard.Show();$dashboard.Activate();Update-NGTray})
 $timer=New-Object Windows.Forms.Timer;$timer.Interval=5000;$timer.Add_Tick({Update-NGTray})
 Update-NGTray;$timer.Start()
 try {[Windows.Forms.Application]::Run()} finally {$timer.Stop();$timer.Dispose();$tray.Visible=$false;$tray.Dispose();$menu.Dispose();$dashboard.Dispose()}
} finally {if ($owned) {$mutex.ReleaseMutex()};$mutex.Dispose()}
