[CmdletBinding()]
param([switch]$Settings,[switch]$Diagnostic,[switch]$UpdateCheck,[switch]$SelfTest,[string]$PreviewDirectory)
$ErrorActionPreference='Stop'
$root=$PSScriptRoot
. (Join-Path $root 'settings-lib.ps1')
. (Join-Path $root 'localization.ps1')
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$configPath=Join-Path $root 'config.json'
$installed=Get-NGInstallRoot
$script:NGPalette=@{Background='#F0F4F8';White='#FFFFFF';Ink='#172B41';Muted='#52677D';Border='#D7E2EB';Blue='#1A609E';Navy='#173A5C';Green='#137A53';Amber='#A56108';Red='#A83232';Pale='#E8F0F8'}
$script:lastNotice=$null;$script:lastGoogleNotice=$null;$script:lastNoticeAt=[datetime]::MinValue;$script:heartbeatAt=[datetime]::MinValue
function NGColor([string]$name){return [Drawing.ColorTranslator]::FromHtml($script:NGPalette[$name])}
function NGFont([single]$size=10,[bool]$bold=$false){
 $name='Segoe UI';if((Get-NGLanguage) -eq 'zh-CN'){$name='Microsoft YaHei UI'}
 $style=[Drawing.FontStyle]::Regular;if($bold){$style=[Drawing.FontStyle]::Bold}
 return [Drawing.Font]::new($name,$size,$style)
}
function New-NGLabel([string]$value,[single]$size=10,[string]$color='Ink',[bool]$bold=$false) {
 $l=New-Object Windows.Forms.Label;$l.Text=$value;$l.Font=NGFont $size $bold;$l.ForeColor=NGColor $color
 $l.Dock='Fill';$l.TextAlign='MiddleLeft';$l.AutoEllipsis=$true;$l.Margin=[Windows.Forms.Padding]::new(3)
 return $l
}
function New-NGForm([string]$title,[int]$width=890,[int]$height=635) {
 $f=New-Object Windows.Forms.Form;$f.Text=$title;$f.ClientSize=[Drawing.Size]::new($width,$height);$f.StartPosition='CenterScreen'
 $f.MinimumSize=[Drawing.Size]::new([math]::Min($width,770),[math]::Min($height,555));$f.Font=NGFont 10
 $f.BackColor=NGColor Background;$f.ForeColor=NGColor Ink;$f.AutoScaleMode='Dpi'
 return $f
}
function New-NGLayout([int]$columns,[int]$rows) {
 $p=New-Object Windows.Forms.TableLayoutPanel;$p.Dock='Fill';$p.ColumnCount=$columns;$p.RowCount=$rows;$p.Margin=[Windows.Forms.Padding]::new(0);return $p
}
function Add-NGRowStyle($p,[string]$kind,[single]$height){[void]$p.RowStyles.Add([Windows.Forms.RowStyle]::new([Windows.Forms.SizeType]$kind,$height))}
function Add-NGColStyle($p,[string]$kind,[single]$width){[void]$p.ColumnStyles.Add([Windows.Forms.ColumnStyle]::new([Windows.Forms.SizeType]$kind,$width))}
function New-NGButton([string]$label,[scriptblock]$handler,[switch]$Primary) {
 $b=New-Object Windows.Forms.Button;$b.Text=$label;$b.Font=NGFont 10 $true;$b.AutoSize=$true;$b.MinimumSize=[Drawing.Size]::new(110,38)
 $b.FlatStyle='Flat';$b.FlatAppearance.BorderSize=1;$b.FlatAppearance.BorderColor=NGColor Border;$b.BackColor=NGColor White;$b.ForeColor=NGColor Ink
 if($Primary){$b.BackColor=NGColor Blue;$b.ForeColor=NGColor White;$b.FlatAppearance.BorderColor=NGColor Blue}
 if($handler){$b.Add_Click($handler)};return $b
}
function New-NGHeader([string]$title,[string]$subtitle) {
 $p=New-NGLayout 2 2;$p.BackColor=NGColor Navy;$p.Padding=[Windows.Forms.Padding]::new(14,4,14,4)
 Add-NGColStyle $p Percent 77;Add-NGColStyle $p Percent 23
 Add-NGRowStyle $p Percent 59;Add-NGRowStyle $p Percent 41
 $a=New-NGLabel $title 17 White $true;$b=New-NGLabel $subtitle 9 White
 $v=New-NGLabel "v$NGVersion" 10 White;$v.TextAlign='MiddleRight'
 $p.Controls.Add($a,0,0);$p.Controls.Add($b,0,1);$p.Controls.Add($v,1,0);$p.SetRowSpan($v,2)
 return $p
}
function New-NGCard([string]$title) {
 $p=New-NGLayout 1 3;$p.BackColor=NGColor White;$p.Padding=[Windows.Forms.Padding]::new(13,8,13,8);$p.Margin=[Windows.Forms.Padding]::new(0,7,8,7)
 Add-NGColStyle $p Percent 100;Add-NGRowStyle $p Absolute 26;Add-NGRowStyle $p Absolute 42;Add-NGRowStyle $p Percent 100
 $a=New-NGLabel $title 10 Muted $true;$v=New-NGLabel '--' 16 Ink $true;$note=New-NGLabel '' 9 Muted
 $p.Controls.Add($a,0,0);$p.Controls.Add($v,0,1);$p.Controls.Add($note,0,2)
 $p.Tag=[pscustomobject]@{Value=$v;Note=$note};return $p
}
function Start-NGChild([string]$name,[string]$arguments='', [switch]$Elevated) {
 $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $params='-NoLogo -NoProfile -STA -ExecutionPolicy RemoteSigned -File "'+(Join-Path $root $name)+'" '+$arguments
 if($Elevated){Start-Process -FilePath $exe -ArgumentList $params -Verb RunAs -WindowStyle Hidden}
 else{Start-Process -FilePath $exe -ArgumentList $params -WindowStyle Hidden}
}
function Show-NGError([string]$message) {[void][Windows.Forms.MessageBox]::Show($message,(Get-NGText AppTitle),'OK','Warning')}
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
function Get-NGDisplayState($s,[datetime]$now,[int]$interval=15) {
 if(-not $s){return 'NO_STATUS'}
 try{
  $age=($now-[datetimeoffset]::Parse([string]$s.Time).UtcDateTime).TotalSeconds
  if($age -gt [math]::Max(180,$interval+120) -or $age -lt -60){return 'STALE'}
  if($s.State -notmatch '^[A-Z0-9_]+$'){return 'UNKNOWN'}
  return [string]$s.State
 }catch{return 'UNKNOWN'}
}
function Format-NGTime($value){
 if(-not $value){return (Get-NGText NotTested)}
 try{return [datetimeoffset]::Parse([string]$value).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')}catch{return (Get-NGText Unknown)}
}
function New-NGDashboard {
 $f=New-NGForm (Get-NGText AppTitle) 910 635
 $body=New-NGLayout 1 5;$body.Padding=[Windows.Forms.Padding]::new(16)
 Add-NGColStyle $body Percent 100;Add-NGRowStyle $body Absolute 72;Add-NGRowStyle $body Absolute 122;Add-NGRowStyle $body Percent 100;Add-NGRowStyle $body Absolute 44;Add-NGRowStyle $body Absolute 45
 $body.Controls.Add((New-NGHeader (Get-NGText Dashboard) (Get-NGText Subtitle)),0,0)
 $cards=New-NGLayout 3 1
 foreach($i in 1..3){Add-NGColStyle $cards Percent 33.333}
 Add-NGRowStyle $cards Percent 100
 $net=New-NGCard (Get-NGText Network);$google=New-NGCard (Get-NGText Google);$sample=New-NGCard (Get-NGText Session);$sample.Margin=[Windows.Forms.Padding]::new(0,7,0,7)
 $cards.Controls.Add($net,0,0);$cards.Controls.Add($google,1,0);$cards.Controls.Add($sample,2,0);$body.Controls.Add($cards,0,1)
 $detail=New-NGLayout 4 8;$detail.BackColor=NGColor White;$detail.Padding=[Windows.Forms.Padding]::new(12,8,12,8)
 foreach($n in @(21,29,21,29)){Add-NGColStyle $detail Percent $n}
 Add-NGRowStyle $detail Absolute 33
 foreach($i in 1..7){Add-NGRowStyle $detail Percent 14.2857}
 $title=New-NGLabel (Get-NGText Details) 13 Ink $true;$detail.Controls.Add($title,0,0);$detail.SetColumnSpan($title,4)
 $keys=@('Proxy','Ordinary','Dns','Gateway','ProxyPort','ClashGui','ClashCore','Service','Controller','Tun','RuntimeTun','TunTrialBlocked','Failures','Recoveries')
 $values=@{}
 for($i=0;$i -lt $keys.Count;$i++){
  $r=1+[int][math]::Floor($i/2);$col=2*($i%2);$key=$keys[$i]
  $caption=New-NGLabel (Get-NGText $key) 9 Muted
  $v=New-NGLabel (Get-NGText NotTested) 10 Ink $true
  $detail.Controls.Add($caption,$col,$r);$detail.Controls.Add($v,$col+1,$r);$values[$key]=$v
 }
 $body.Controls.Add($detail,0,2)
 $note=New-NGLabel ((Get-NGText GoogleNote)+[Environment]::NewLine+(Get-NGText SamplingNote)) 9 Muted;$note.AutoEllipsis=$false
 $body.Controls.Add($note,0,3)
 $actions=New-Object Windows.Forms.FlowLayoutPanel;$actions.Dock='Fill';$actions.WrapContents=$false;$actions.Padding=[Windows.Forms.Padding]::new(0)
 $actions.Controls.Add((New-NGButton (Get-NGText Settings) {Invoke-NGUiAction Settings} -Primary))
 $actions.Controls.Add((New-NGButton (Get-NGText History) {Invoke-NGUiAction History}))
 $actions.Controls.Add((New-NGButton (Get-NGText Diagnostics) {Invoke-NGUiAction Diagnostics}))
 $actions.Controls.Add((New-NGButton (Get-NGText Updates) {Invoke-NGUiAction Updates}))
 $body.Controls.Add($actions,0,4);$f.Controls.Add($body)
 $f.Tag=[pscustomobject]@{Network=$net.Tag;Google=$google.Tag;Samples=$sample.Tag;Values=$values;Actions=$actions;Header=$body.GetControlFromPosition(0,0)}
 return $f
}
function Set-NGDetail($form,[string]$key,[string]$text,[string]$color='Ink'){
 $form.Tag.Values[$key].Text=$text;$form.Tag.Values[$key].ForeColor=NGColor $color
}
function Set-NGProbeDetail($form,[string]$key,$value){
 $color='Muted';if($null -ne $value){if($value -eq $true){$color='Green'}else{$color='Red'}}
 Set-NGDetail $form $key (Get-NGProbeLabel $value) $color
}
function Update-NGDashboard($form,$s,$c,[string]$display){
 $t=$form.Tag;$t.Network.Value.Text=Get-NGStateLabel $display
 $t.Network.Value.ForeColor=NGColor Amber
 if($display -like 'HEALTHY_*'){$t.Network.Value.ForeColor=NGColor Green}
 $t.Network.Note.Text=Get-NGText NoStatusHelp
 $t.Google.Value.Text=Get-NGText NotTested;$t.Google.Value.ForeColor=NGColor Muted;$t.Google.Note.Text=Get-NGText GoogleNote
 $t.Samples.Value.Text='--';$t.Samples.Note.Text=Get-NGText NotTested
 foreach($key in $t.Values.Keys){Set-NGDetail $form $key (Get-NGText NotTested) Muted}
 if($display -eq 'STALE'){$t.Network.Note.Text=Get-NGText StaleHelp;return}
 if(-not $s -or $display -in @('NO_STATUS','UNKNOWN')){return}
 $t.Network.Note.Text=(Get-NGModeLabel (Get-NGValue $s 'Mode'))+' | '+(Get-NGText LastCheck)+' '+(Format-NGTime (Get-NGValue $s 'Time'))
 $g=Get-NGValue $s 'GoogleProbe'
 if($g){
  $ok=Get-NGValue $g 'Success'
  $t.Google.Value.Text=(Get-NGProbeLabel $ok)
  if($ok){$t.Google.Value.Text+=' | '+$g.ElapsedMs+' ms';$t.Google.Value.ForeColor=NGColor Green}
  else{$t.Google.Value.ForeColor=NGColor Amber}
  $route=Get-NGText OrdinaryRoute;if($g.Route -eq 'Proxy'){$route=Get-NGText ProxyRoute}
  $extra='HTTP '+$g.HttpCode;if(-not $ok){$extra=Get-NGText ('Failure_'+$g.Failure)}
  $t.Google.Note.Text=$route+' | '+$extra+' | '+(Format-NGTime $g.CheckedAt)
 }elseif($c -and -not $c.EnableGoogleCheck){$t.Google.Value.Text=Get-NGText Off}
 $m=Get-NGValue $s 'SessionMetrics'
 if($m){
  $t.Samples.Value.Text=([string]$m.HealthySamplePercent)+'%'
  $t.Samples.Value.ForeColor=NGColor Blue
  $t.Samples.Note.Text=(Get-NGText SampleNote) -f $m.HealthySamples,$m.Samples
 }
 Set-NGProbeDetail $form Proxy (Get-NGValue $s 'ProxyHttps')
 Set-NGProbeDetail $form Ordinary (Get-NGValue $s 'DirectRouteHttps')
 Set-NGProbeDetail $form Dns (Get-NGValue $s 'Dns')
 Set-NGProbeDetail $form Gateway (Get-NGValue $s 'GatewayPing')
 $port=Get-NGValue $s 'LocalProxyPort'
 if($null -ne $port){$color='Red';if($port){$color='Green'};Set-NGDetail $form ProxyPort (([string](Get-NGValue $s 'ProxyPort'))+' | '+(Get-NGProbeLabel $port)) $color}
 $cl=Get-NGValue $s 'Clash';$api=Get-NGValue $s 'Controller'
 foreach($key in @('ClashGui','ClashCore')){
  $field='GuiRunning';if($key -eq 'ClashCore'){$field='CoreRunning'}
  $v=Get-NGValue $cl $field
  if($null -ne $v){$k='Stopped';$co='Amber';if($v){$k='Running';$co='Green'};Set-NGDetail $form $key (Get-NGText $k) $co}
 }
 if($cl){Set-NGDetail $form Service (Get-NGText ([string]$cl.ServiceStatus))}
 if($api){Set-NGDetail $form Controller (Get-NGText ([string]$api.State)) Muted}
 Set-NGDetail $form Tun (Get-NGEnabledLabel (Get-NGValue $s 'TunConfigured'))
 Set-NGDetail $form RuntimeTun (Get-NGEnabledLabel (Get-NGValue $api 'TunEnabled'))
 Set-NGDetail $form TunTrialBlocked (Get-NGEnabledLabel (Get-NGValue $s 'TunTrialBlocked'))
 Set-NGDetail $form Failures ([string](Get-NGValue $s 'ConsecutiveFailures' '--'))
 Set-NGDetail $form Recoveries ([string](Get-NGValue $m 'RecoveryAttempts' '--'))
}
function New-NGSettingsTab($tabs,[string]$key) {
 $tab=New-Object Windows.Forms.TabPage;$tab.Text=Get-NGText $key;$tab.BackColor=NGColor White;$tab.AutoScroll=$true
 $p=New-NGLayout 2 0;$p.Dock='Top';$p.AutoSize=$true;$p.AutoSizeMode='GrowAndShrink';$p.GrowStyle='AddRows';$p.Padding=[Windows.Forms.Padding]::new(14,8,14,8)
 Add-NGColStyle $p Percent 73;Add-NGColStyle $p Percent 27
 $tab.Controls.Add($p);$tabs.TabPages.Add($tab)
 return $p
}
function Add-NGSettingSection($p,[string]$key,[string]$color='Blue',[single]$height=42){
 $r=$p.RowCount;$p.RowCount=$r+1;Add-NGRowStyle $p Absolute $height
 $l=New-NGLabel (Get-NGText $key) 11 $color $true;$p.Controls.Add($l,0,$r);$p.SetColumnSpan($l,2)
}
function Add-NGSettingField($p,[string]$key,$control){
 $r=$p.RowCount;$p.RowCount=$r+1;Add-NGRowStyle $p Absolute 40
 $l=New-NGLabel (Get-NGText $key) 10 Muted;$p.Controls.Add($l,0,$r);$control.Dock='Fill';$control.Margin=[Windows.Forms.Padding]::new(3,5,3,5);$p.Controls.Add($control,1,$r)
}
function Add-NGSettingCheck($p,[string]$key,$c,$checks,[switch]$Risk) {
 $r=$p.RowCount;$p.RowCount=$r+1;Add-NGRowStyle $p Absolute 38
 $cb=New-Object Windows.Forms.CheckBox;$cb.Text=Get-NGText $key;$cb.Checked=[bool]$c.$key;$cb.Font=NGFont 10;$cb.Dock='Fill';$cb.AutoEllipsis=$true
 if($Risk){$cb.ForeColor=NGColor Amber}else{$cb.ForeColor=NGColor Ink}
 $checks[$key]=$cb;$p.Controls.Add($cb,0,$r);$p.SetColumnSpan($cb,2)
}
function Add-NGSettingNumber($p,[string]$key,$c,$numbers,[int]$minimum,[int]$maximum){
 $n=New-Object Windows.Forms.NumericUpDown;$n.Minimum=$minimum;$n.Maximum=$maximum;$n.Value=$c.$key;$n.Font=NGFont 10
 $numbers[$key]=$n;Add-NGSettingField $p $key $n
}
function New-NGSettings($c,[switch]$Test) {
 $form=New-NGForm ((Get-NGText Settings)+' | NetworkGuard') 805 590
 $body=New-NGLayout 1 4;$body.Padding=[Windows.Forms.Padding]::new(16);Add-NGColStyle $body Percent 100
 Add-NGRowStyle $body Absolute 68;Add-NGRowStyle $body Absolute 43;Add-NGRowStyle $body Percent 100;Add-NGRowStyle $body Absolute 51
 $body.Controls.Add((New-NGHeader (Get-NGText Settings) (Get-NGText Subtitle)),0,0)
 $intro=New-NGLabel (Get-NGText SettingsIntro) 9 Muted;$intro.AutoEllipsis=$false;$body.Controls.Add($intro,0,1)
 $tabs=New-Object Windows.Forms.TabControl;$tabs.Dock='Fill';$tabs.Font=NGFont 10;$tabs.Padding=[Drawing.Point]::new(12,6)
 $general=New-NGSettingsTab $tabs GeneralTab;$recovery=New-NGSettingsTab $tabs RecoveryTab;$history=New-NGSettingsTab $tabs HistoryTab
 $checks=@{};$numbers=@{}
 Add-NGSettingSection $general GeneralSection
 $mode=New-Object Windows.Forms.ComboBox;$mode.DropDownStyle='DropDownList';$mode.Items.AddRange([object[]]@((Get-NGModeLabel Monitor),(Get-NGModeLabel SafeAuto)));$mode.SelectedIndex=@('Monitor','SafeAuto').IndexOf([string]$c.Mode)
 Add-NGSettingField $general Mode $mode
 $lang=New-Object Windows.Forms.ComboBox;$lang.DropDownStyle='DropDownList';$lang.Items.AddRange([object[]]@((Get-NGText LanguageAuto),(Get-NGText LanguageChinese),(Get-NGText LanguageEnglish)));$lang.SelectedIndex=@('auto','zh-CN','en-US').IndexOf([string]$c.Language)
 Add-NGSettingField $general Language $lang
 Add-NGSettingNumber $general IntervalSec $c $numbers 15 300
 Add-NGSettingCheck $general EnableGoogleCheck $c $checks
 Add-NGSettingNumber $general GoogleIntervalSec $c $numbers 30 3600
 Add-NGSettingCheck $general AllowDirectDiagnostics $c $checks
 Add-NGSettingSection $recovery SafeSection
 Add-NGSettingCheck $recovery AutoFlushDns $c $checks
 Add-NGSettingCheck $recovery AllowClashServiceStart $c $checks
 Add-NGSettingNumber $recovery FailThreshold $c $numbers 3 20
 Add-NGSettingNumber $recovery CooldownSec $c $numbers 60 3600
 Add-NGSettingNumber $recovery MinDnsFlushIntervalSec $c $numbers 900 86400
 Add-NGSettingSection $recovery RiskSection Amber
 Add-NGSettingSection $recovery RiskHelp Muted 49
 foreach($key in @('AllowClashServiceRestart','AllowDirectFallback','AllowApiDnsFlush','AllowTunRecovery')){Add-NGSettingCheck $recovery $key $c $checks -Risk}
 Add-NGSettingSection $history HistorySection
 Add-NGSettingCheck $history EnableHistory $c $checks
 Add-NGSettingNumber $history HistoryIntervalSec $c $numbers 60 3600
 Add-NGSettingCheck $history EnableNotifications $c $checks
 $body.Controls.Add($tabs,0,2)
 $buttons=New-Object Windows.Forms.FlowLayoutPanel;$buttons.Dock='Fill';$buttons.FlowDirection='RightToLeft';$buttons.WrapContents=$false;$buttons.Padding=[Windows.Forms.Padding]::new(0,6,0,0)
 $save=New-NGButton (Get-NGText Save) $null -Primary
 $cancel=New-NGButton (Get-NGText Cancel) $null;$cancel.DialogResult='Cancel'
 $buttons.Controls.Add($save);$buttons.Controls.Add($cancel);$body.Controls.Add($buttons,0,3);$form.Controls.Add($body);$form.CancelButton=$cancel
 $hash='';if(-not $Test -and (Test-Path -LiteralPath $configPath)){$hash=(Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash}
 $form.Tag=[pscustomobject]@{Config=$c;Mode=$mode;Language=$lang;Checks=$checks;Numbers=$numbers;Save=$save;Hash=$hash;Tabs=$tabs}
 if(-not $Test){$save.Add_Click({param($sender,$e)Save-NGSettingsForm ($sender.FindForm())})}
 return $form
}
function Stop-NGTask([string]$name){
 $t=Get-ScheduledTask -TaskName $name -ErrorAction Stop
 if($t.State -eq 'Running'){Stop-ScheduledTask -TaskName $name -ErrorAction Stop}
 for($i=0;$i -lt 20;$i++){if((Get-ScheduledTask -TaskName $name -ErrorAction Stop).State -ne 'Running'){return};Start-Sleep -Milliseconds 500}
 throw 'Task did not stop'
}
function Get-NGSettingsValues($ctx){
 $next=($ctx.Config|ConvertTo-Json -Depth 8|ConvertFrom-Json)
 if($ctx.Mode.SelectedIndex -lt 0 -or $ctx.Language.SelectedIndex -lt 0){throw (Get-NGText ConfigInvalid)}
 $next.Mode=@('Monitor','SafeAuto')[$ctx.Mode.SelectedIndex]
 $next.Language=@('auto','zh-CN','en-US')[$ctx.Language.SelectedIndex]
 foreach($k in $ctx.Checks.Keys){$next.$k=[bool]$ctx.Checks[$k].Checked}
 foreach($k in $ctx.Numbers.Keys){$next.$k=[int]$ctx.Numbers[$k].Value}
 return $next
}
function Save-NGSettingsForm($form) {
 $ctx=$form.Tag;$next=$null
 try{
  $next=Get-NGSettingsValues $ctx
  if(($next.AllowDirectFallback -or $next.AllowTunRecovery) -and -not $next.AllowDirectDiagnostics){Show-NGError (Get-NGText NeedDirect);return}
  [void](Test-NGConfig $next)
 }catch{Show-NGError (Get-NGText ConfigInvalid);return}
 if($next.AllowDirectFallback -or $next.AllowTunRecovery -or $next.AllowClashServiceRestart -or $next.AllowApiDnsFlush){
  $answer=[Windows.Forms.MessageBox]::Show((Get-NGText RiskConfirm),(Get-NGText RiskConfirmTitle),'YesNo','Warning')
  if($answer -ne 'Yes'){return}
 }
 $names=@('NetworkGuard','NetworkGuardTray');$was=@{};$before=$null;$wrote=$false;$touched=$false
 try{
  if((Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash -ne $ctx.Hash){Show-NGError (Get-NGText ConfigChanged);return}
  $before=Read-NGJson $configPath
  foreach($n in $names){
   $task=Get-ScheduledTask -TaskName $n -ErrorAction Stop
   $file='guard.ps1';if($n -eq 'NetworkGuardTray'){$file='tray.ps1'}
   if($task.Actions.WorkingDirectory -ne $installed -or $task.Actions.Arguments -notlike "*$(Join-Path $installed $file)*"){throw 'Unexpected task'}
   $was[$n]=$task.State -eq 'Running'
  }
  $ctx.Save.Enabled=$false;$ctx.Save.Text=Get-NGText Apply;$form.Refresh()
  $touched=$true
  Stop-NGTask NetworkGuard
  Write-NGJson $configPath $next;$wrote=$true
  Start-ScheduledTask -TaskName NetworkGuard -ErrorAction Stop
  Stop-NGTask NetworkGuardTray
  Start-ScheduledTask -TaskName NetworkGuardTray -ErrorAction Stop
  $form.DialogResult='OK';$form.Close()
 }catch{
  if($touched){
   if($wrote){
    try{Stop-NGTask NetworkGuard;Write-NGJson $configPath $before}catch{}
   }
   foreach($n in $names){if($was[$n]){Start-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue}}
  }
  $ctx.Save.Enabled=$true;$ctx.Save.Text=Get-NGText Save
  Show-NGError (Get-NGText RestartFailed)
 }
}
function New-NGToolForm([string]$kind) {
 $title=Get-NGText Diagnostics;if($kind -eq 'Updates'){$title=Get-NGText Updates}
 $f=New-NGForm ($title+' | NetworkGuard') 880 575
 $body=New-NGLayout 1 5;$body.Padding=[Windows.Forms.Padding]::new(16)
 Add-NGColStyle $body Percent 100;Add-NGRowStyle $body Absolute 68;Add-NGRowStyle $body Absolute 70;Add-NGRowStyle $body Percent 100;Add-NGRowStyle $body Absolute 42;Add-NGRowStyle $body Absolute 43
 $sub=Get-NGText ReadOnly;if($kind -eq 'Updates'){$sub=Get-NGText UpdateNote}
 $body.Controls.Add((New-NGHeader $title $sub),0,0)
 $summary=New-NGLabel (Get-NGText Checking) 11 Ink $true;$summary.AutoEllipsis=$false;$body.Controls.Add($summary,0,1)
 $grid=New-Object Windows.Forms.DataGridView;$grid.Dock='Fill';$grid.BackgroundColor=NGColor White;$grid.BorderStyle='None';$grid.ReadOnly=$true;$grid.AllowUserToAddRows=$false;$grid.AllowUserToDeleteRows=$false;$grid.AllowUserToResizeRows=$false;$grid.RowHeadersVisible=$false;$grid.AutoSizeColumnsMode='Fill';$grid.SelectionMode='FullRowSelect';$grid.MultiSelect=$false
 $grid.EnableHeadersVisualStyles=$false;$grid.ColumnHeadersDefaultCellStyle.BackColor=NGColor Navy;$grid.ColumnHeadersDefaultCellStyle.ForeColor=NGColor White;$grid.ColumnHeadersDefaultCellStyle.Font=NGFont 10 $true;$grid.ColumnHeadersHeight=33;$grid.RowTemplate.Height=30
 $grid.DefaultCellStyle.Font=NGFont 10;$grid.DefaultCellStyle.ForeColor=NGColor Ink;$grid.AlternatingRowsDefaultCellStyle.BackColor=NGColor Background
 $grid.DefaultCellStyle.SelectionBackColor=NGColor Pale;$grid.DefaultCellStyle.SelectionForeColor=NGColor Ink
 $fields=@('Target','Route','Result','Http','Latency','Reason')
 if($kind -eq 'Updates'){$fields=@('Target','Result')}
 foreach($key in $fields){[void]$grid.Columns.Add($key,(Get-NGText $key))}
 if($kind -ne 'Updates'){$grid.Columns['Target'].FillWeight=200;$grid.Columns['Http'].FillWeight=55;$grid.Columns['Latency'].FillWeight=85}
 $body.Controls.Add($grid,0,2)
 $note=New-NGLabel (Get-NGText PrivacyNote) 9 Muted;if($kind -eq 'Updates'){$note.Text=Get-NGText UpdateNote};$note.AutoEllipsis=$false;$body.Controls.Add($note,0,3)
 $actions=New-Object Windows.Forms.FlowLayoutPanel;$actions.Dock='Fill'
 $copy=New-NGButton (Get-NGText CopyJson) {param($sender,$e)$ctx=$sender.FindForm().Tag;if($ctx.Raw){[Windows.Forms.Clipboard]::SetText($ctx.Raw)}};$copy.Enabled=$false
 $open=New-NGButton (Get-NGText UpdateOpen) {param($sender,$e)$url=$sender.FindForm().Tag.ReleaseUrl;if($url -match '^https://github\.com/haohaomin/NetworkGuard/releases/tag/v[0-9]+(?:\.[0-9]+){2}(?:-rc\.[0-9]+)?$'){Start-Process $url}} -Primary;$open.Enabled=$false;$open.Visible=($kind -eq 'Updates')
 $close=New-NGButton (Get-NGText Close) {param($sender,$e)$sender.FindForm().Close()}
 foreach($b in @($open,$copy,$close)){$actions.Controls.Add($b)}
 $body.Controls.Add($actions,0,4);$f.Controls.Add($body)
 $f.Tag=[pscustomobject]@{Kind=$kind;Summary=$summary;Grid=$grid;Note=$note;Copy=$copy;Open=$open;Raw='';ReleaseUrl='';Process=$null;OutTask=$null;ErrTask=$null;Timer=$null}
 return $f
}
function Set-NGToolResult($form,$result,[string]$raw){
 $ctx=$form.Tag;$ctx.Raw=$raw;$ctx.Copy.Enabled=$true;$ctx.Grid.Rows.Clear()
 if($ctx.Kind -eq 'Updates'){
  $status=Get-NGText UpdateNoNew;if($result.UpdateAvailable){$status=Get-NGText UpdateAvailable}
  $ctx.Summary.Text=$status
  [void]$ctx.Grid.Rows.Add((Get-NGText UpdateCurrent),[string]$result.InstalledVersion)
  [void]$ctx.Grid.Rows.Add((Get-NGText UpdateLatest),[string]$result.LatestCompatibleTag)
  [void]$ctx.Grid.Rows.Add((Get-NGText Preview),(Get-NGEnabledLabel $result.Preview))
  [void]$ctx.Grid.Rows.Add((Get-NGText Package),(Get-NGProbeLabel $result.PackageAvailable))
  $ctx.ReleaseUrl=[string]$result.ReleaseUrl;$ctx.Open.Enabled=($ctx.ReleaseUrl -match '^https://github\.com/haohaomin/NetworkGuard/releases/tag/v[0-9]+(?:\.[0-9]+){2}(?:-rc\.[0-9]+)?$')
 }else{
  $ctx.Summary.Text=(Get-NGStateLabel $result.Health.State)+' | '+(Get-NGText Gateway)+': '+(Get-NGProbeLabel $result.GatewayPing)+[Environment]::NewLine+(Get-NGText Controller)+': '+(Get-NGText ([string]$result.Controller.State))
  foreach($p in @($result.ProxyProbes)+@($result.OrdinaryRouteProbes)){
   if(-not $p){continue}
   $route=Get-NGText OrdinaryRoute;if($p.Route -eq 'Proxy'){$route=Get-NGText ProxyRoute}
   $name=([uri]$p.Target).DnsSafeHost
   if($name -eq 'www.google.com'){$name='Google (204)'}
   $i=$ctx.Grid.Rows.Add($name,$route,(Get-NGProbeLabel $p.Success),[string]$p.HttpCode,[string]$p.ElapsedMs,(Get-NGText ('Failure_'+$p.Failure)))
   $co='Red';if($p.Success){$co='Green'};$ctx.Grid.Rows[$i].Cells[2].Style.ForeColor=NGColor $co
  }
  foreach($p in @($result.DnsProbes)){if($p){[void]$ctx.Grid.Rows.Add([string]$p.Name,(Get-NGText Dns),(Get-NGProbeLabel $p.Success),'--','--','--')}}
  if($ctx.Grid.Rows.Count -eq 0){$ctx.Note.Text=(Get-NGText NotTested)+' | '+(Get-NGText PrivacyNote)}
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
 $timer=New-Object Windows.Forms.Timer;$timer.Interval=350;$timer.Tag=$form;$ctx.Timer=$timer
 $timer.Add_Tick({
  param($sender,$e)
  $form=$sender.Tag;$ctx=$form.Tag
  if(-not $ctx.Process.HasExited){return}
  $sender.Stop()
  try{
   $raw=$ctx.OutTask.GetAwaiter().GetResult();$null=$ctx.ErrTask.GetAwaiter().GetResult()
   if($ctx.Process.ExitCode -ne 0){throw 'Child process failed'}
   $result=$raw|ConvertFrom-Json;Set-NGToolResult $form $result $raw
  }catch{$ctx.Summary.Text=Get-NGText CheckFailed;$ctx.Summary.ForeColor=NGColor Red}
 })
 $timer.Start()
}
function Show-NGTool([string]$kind){
 $f=New-NGToolForm $kind
 $f.Add_Shown({param($sender,$e)try{Start-NGToolProcess $sender}catch{$sender.Tag.Summary.Text=Get-NGText CheckFailed}})
 try{[void]$f.ShowDialog()}finally{
  $ctx=$f.Tag
  if($ctx.Timer){$ctx.Timer.Stop();$ctx.Timer.Dispose()}
  if($ctx.Process){try{if(-not $ctx.Process.HasExited){$ctx.Process.Kill()}}catch{};$ctx.Process.Dispose()}
  $f.Dispose()
 }
}
function New-NGIcon([string]$color) {
 if(-not ('NetworkGuard.IconNative' -as [type])){
  Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace NetworkGuard { public static class IconNative { [DllImport("user32.dll")] public static extern bool DestroyIcon(IntPtr h); } }
'@
 }
 $bitmap=[Drawing.Bitmap]::new(32,32);$g=[Drawing.Graphics]::FromImage($bitmap);$g.SmoothingMode='AntiAlias'
 $brush=[Drawing.SolidBrush]::new((NGColor $color));$white=[Drawing.Pen]::new([Drawing.Color]::White,2.6);$white.StartCap='Round';$white.EndCap='Round';$white.LineJoin='Round'
 try{
  $g.Clear([Drawing.Color]::Transparent);$g.FillEllipse($brush,1,1,30,30)
  $points=[Drawing.Point[]]@([Drawing.Point]::new(8,7),[Drawing.Point]::new(16,4),[Drawing.Point]::new(24,7),[Drawing.Point]::new(23,17),[Drawing.Point]::new(16,24),[Drawing.Point]::new(9,17),[Drawing.Point]::new(8,7))
  $g.DrawLines($white,$points)
  if($color -eq 'Green'){$g.DrawLines($white,[Drawing.Point[]]@([Drawing.Point]::new(11,14),[Drawing.Point]::new(15,18),[Drawing.Point]::new(21,11)))}
  else{$g.DrawLine($white,16,10,16,16);$g.DrawLine($white,16,19,16,20)}
  $h=$bitmap.GetHicon();try{$temp=[Drawing.Icon]::FromHandle($h);return $temp.Clone()}finally{[void][NetworkGuard.IconNative]::DestroyIcon($h)}
 }finally{$white.Dispose();$brush.Dispose();$g.Dispose();$bitmap.Dispose()}
}
function Update-NGTray {
 try{
  $s=Read-NGJson (Join-Path $root 'status.json');$c=Read-NGJson $configPath
  $now=[datetime]::UtcNow;$interval=15;if($c){$interval=[int]$c.IntervalSec}
  $display=Get-NGDisplayState $s $now $interval
  $googleKey='NotTested';$gp=Get-NGValue $s 'GoogleProbe'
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
  Update-NGDashboard $dashboard $s $c $display
  if(($now-$script:heartbeatAt).TotalSeconds -ge 30){
   $dir=Join-Path $env:LOCALAPPDATA 'NetworkGuard';New-Item -ItemType Directory -Path $dir -Force|Out-Null
   Write-NGJson (Join-Path $dir 'tray-status.json') ([ordered]@{Version=$NGVersion;Time=$now.ToString('o');State=$display;Language=(Get-NGLanguage);Google=$googleKey})
   $script:heartbeatAt=$now
  }
 }catch{
  $tray.Icon=$icons.Warn;$tray.Text='NetworkGuard: '+(Get-NGText Unknown)
  Update-NGDashboard $dashboard $null $null 'UNKNOWN'
 }
}
function Export-NGPreview($form,[string]$path){
 $form.Show();$form.Refresh();[Windows.Forms.Application]::DoEvents()
 $bmp=[Drawing.Bitmap]::new($form.Width,$form.Height)
 try{$form.DrawToBitmap($bmp,[Drawing.Rectangle]::new(0,0,$form.Width,$form.Height));$bmp.Save($path,[Drawing.Imaging.ImageFormat]::Png)}finally{$bmp.Dispose();$form.Hide()}
}
if($SelfTest){
 $sample=Read-NGJson (Join-Path $root 'config.example.json');[void](Test-NGConfig $sample)
 if(@(Compare-Object @($script:NGCatalog['en-US'].Keys|Sort-Object) @($script:NGCatalog['zh-CN'].Keys|Sort-Object)).Count -ne 0){throw 'Translation keys differ'}
 $now=[datetime]::UtcNow
 $status=[pscustomobject]@{Version=$NGVersion;State='HEALTHY_PROXY';Time=$now.ToString('o');Mode='SafeAuto';ProxyHttps=$true;DirectRouteHttps=$null;Dns=$null;GatewayPing=$null;LocalProxyPort=$true;ProxyPort=7890;TunConfigured=$false;TunTrialBlocked=$false;ConsecutiveFailures=0;Clash=[pscustomobject]@{GuiRunning=$true;CoreRunning=$true;ServiceStatus='Running'};Controller=[pscustomobject]@{State='UnavailableOrUnverified';TunEnabled=$null};GoogleProbe=[pscustomobject]@{Route='Proxy';Status='Pass';Success=$true;ElapsedMs=540;HttpCode='204';Failure='None';CheckedAt=$now.ToString('o')};SessionMetrics=[pscustomobject]@{Samples=157;HealthySamples=157;HealthySamplePercent=100;RecoveryAttempts=0}}
 foreach($lang in @('zh-CN','en-US')){
  Set-NGLanguage $lang;$sample.Language=$lang
  $a=New-NGSettings $sample -Test;$b=New-NGDashboard;$d=New-NGToolForm Diagnostics;$u=New-NGToolForm Updates
  try{
   if($a.Tag.Checks.Count -ne 10 -or $a.Tag.Numbers.Count -ne 6 -or $b.Tag.Values.Count -ne 14 -or $a.Tag.Tabs.TabPages.Count -ne 3){throw 'UI construction failed'}
   $next=Get-NGSettingsValues $a.Tag;[void](Test-NGConfig $next)
   if($next.Language -ne $lang -or $next.Mode -ne $sample.Mode){throw 'Settings mapping failed'}
   Update-NGDashboard $b $status $sample 'HEALTHY_PROXY'
   if($b.Tag.Values.Dns.Text -ne (Get-NGText NotTested) -or $b.Tag.Google.Value.Text -notmatch '540' -or $b.Tag.Network.Value.Text -ne (Get-NGStateLabel 'HEALTHY_PROXY')){throw 'Localized dashboard failed'}
   $mock=[pscustomobject]@{Health=$status;GatewayPing=$true;Controller=$status.Controller;ProxyProbes=@([pscustomobject]@{Target='https://www.google.com/generate_204';Route='Proxy';HttpCode='204';ElapsedMs=540;Failure='None';Success=$true});OrdinaryRouteProbes=@();DnsProbes=@()}
   Set-NGToolResult $d $mock '{}'
   if($d.Tag.Grid.Rows.Count -ne 1 -or -not $d.Tag.Copy.Enabled){throw 'Diagnostic view failed'}
   Set-NGToolResult $u ([pscustomobject]@{InstalledVersion=$NGVersion;LatestCompatibleTag='v1.0.0-rc.2';UpdateAvailable=$false;Preview=$true;PackageAvailable=$true;ReleaseUrl='https://github.com/haohaomin/NetworkGuard/releases/tag/v1.0.0-rc.2'}) '{}'
   if($u.Tag.Grid.Rows.Count -ne 4 -or -not $u.Tag.Open.Enabled){throw 'Update view failed'}
   if($PreviewDirectory){
    New-Item -ItemType Directory -Path $PreviewDirectory -Force|Out-Null
    Export-NGPreview $b (Join-Path $PreviewDirectory "dashboard-$lang.png")
    Export-NGPreview $a (Join-Path $PreviewDirectory "settings-$lang.png")
   }
   "PASS: $lang dashboard, 3 settings tabs, 10 switches, 6 numeric controls, diagnostics and updates"
  }finally{$a.Dispose();$b.Dispose();$d.Dispose();$u.Dispose()}
 }
 if((Get-NGDisplayState ([pscustomobject]@{Time=$now.AddHours(-1).ToString('o');State='HEALTHY_PROXY'}) $now) -ne 'STALE'){throw 'Stale status failed'}
 $ico=New-NGIcon Green;$ico.Dispose()
 'PASS: translation catalog, stale-state detection and custom icon'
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
 try{
  try{$owned=$mx.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
  if(-not $owned){return}
  $f=New-NGSettings $c;try{[void]$f.ShowDialog()}finally{$f.Dispose()}
 }finally{if($owned){$mx.ReleaseMutex()};$mx.Dispose()}
 return
}
$mutex=New-Object Threading.Mutex($false,"Local\NetworkGuardTray-$sid");$owned=$false
try{
 try{$owned=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$owned=$true}
 if(-not $owned){return}
 $dashboard=New-NGDashboard
 $dashboard.Add_FormClosing({param($sender,$e)if($e.CloseReason -eq 'UserClosing'){$e.Cancel=$true;$sender.Hide()}})
 $icons=@{Good=(New-NGIcon Green);Warn=(New-NGIcon Amber)}
 $dashboard.Icon=$icons.Good
 $tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=$icons.Good;$tray.Text='NetworkGuard';$tray.Visible=$true
 $menu=New-Object Windows.Forms.ContextMenuStrip;$menu.Font=NGFont 10
 $item=$menu.Items.Add((Get-NGText Dashboard));$item.Add_Click({$dashboard.Show();$dashboard.Activate();Update-NGTray})
 $item=$menu.Items.Add((Get-NGText Settings));$item.Add_Click({Invoke-NGUiAction Settings})
 $item=$menu.Items.Add((Get-NGText History));$item.Add_Click({Invoke-NGUiAction History})
 $item=$menu.Items.Add((Get-NGText Diagnostics));$item.Add_Click({Invoke-NGUiAction Diagnostics})
 $item=$menu.Items.Add((Get-NGText Updates));$item.Add_Click({Invoke-NGUiAction Updates})
 [void]$menu.Items.Add([Windows.Forms.ToolStripSeparator]::new())
 $item=$menu.Items.Add((Get-NGText ExitTray));$item.Add_Click({[Windows.Forms.Application]::ExitThread()})
 $tray.ContextMenuStrip=$menu;$tray.Add_DoubleClick({$dashboard.Show();$dashboard.Activate();Update-NGTray})
 $timer=New-Object Windows.Forms.Timer;$timer.Interval=5000;$timer.Add_Tick({Update-NGTray})
 Update-NGTray;$timer.Start()
 try{[Windows.Forms.Application]::Run()}finally{$timer.Stop();$timer.Dispose();$tray.Visible=$false;$tray.Dispose();$menu.Dispose();$dashboard.Dispose();foreach($i in $icons.Values){$i.Dispose()}}
}finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
