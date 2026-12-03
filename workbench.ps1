# Integrated WPF workspace. Every page is a control in the same Window.
# Page construction never launches an elevated process or opens an external window.
function New-NGPage($content,$tag){return [pscustomobject]@{Content=$content;Tag=$tag}}
function New-NGWorkbench($snapshot,[switch]$Test){
 $w=New-NGWpfWindow (Get-NGText AppTitle) 1120 740
 $app=[pscustomobject]@{
  Window=$w;Test=[bool]$Test;Snapshot=$snapshot;Current='Overview';Pages=@{};Nav=@{};Results=@{};Jobs=@{};Errors=@{};
  PageHost=$null;Title=$null;Subtitle=$null;Health=$null;HealthNote=$null;Footer=$null;Status=$null;Display='NO_STATUS';
  PreferenceLanguage=(Read-NGPreference Language $snapshot.Config.Language);Notifications=(Read-NGPreference Notifications $snapshot.Config.EnableNotifications);
  HistoryDays=30;ApplyJob=$null;PolicyMessage='';PolicyMessageColor='Muted';TestApplyRequests=0;TestToolRequests=0;
  TestPreferences=@{};MenuChanged=$null;Closing=$false
 }
 $w.Tag=$app
 Set-NGLanguage $app.PreferenceLanguage
 Build-NGWorkspace $app
 Set-NGPage $app Overview
 return $app
}
function New-NGNavButton($app,[string]$key){
 $button=New-NGButton $app.Window (Get-NGText ('Shell'+$key)) {param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;Set-NGPage $a ([string]$sender.Tag)}
 $button.Tag=$key;$button.HorizontalContentAlignment='Left';$button.Padding=[Windows.Thickness]::new(13,11,13,11)
 $button.Margin=[Windows.Thickness]::new(0,0,0,6);$button.FontSize=14
 [Windows.Automation.AutomationProperties]::SetAutomationId($button,'NG.Nav.'+$key)
 return $button
}
function Build-NGWorkspace($app){
 $w=$app.Window
 if($app.PageHost){$app.PageHost.Content=$null}
 $app.Pages=@{};$app.Nav=@{}
 $shell=New-NGGrid @('*') @('204','*')
 $shell.SetResourceReference([Windows.Controls.Panel]::BackgroundProperty,'Bg')
 $sidebar=New-NGGrid @('Auto','*','Auto') @('*');$sidebar.Margin=[Windows.Thickness]::new(16,22,16,15)
 $brand=New-NGStack
 $logo=New-NGText 'NG' 18 AccentInk $true;$logo.TextAlignment='Center';$logo.TextWrapping='NoWrap'
 $mark=New-NGBorder $logo Accent 7 9;$mark.Width=48;$mark.Height=42;$mark.HorizontalAlignment='Left'
 Add-NGChild $brand $mark
 $name=New-NGText 'NetworkGuard' 19 NavInk $true;$name.Margin=[Windows.Thickness]::new(0,11,0,3);Add-NGChild $brand $name
 $line=New-NGText (Get-NGText ActivePage) 12 Muted;$line.Margin=[Windows.Thickness]::new(0,0,0,24);Add-NGChild $brand $line;Add-NGCell $sidebar $brand 0 0
 $nav=New-NGStack
 foreach($key in @('Overview','Settings','History','Diagnostics','Updates')){
  $b=New-NGNavButton $app $key;$app.Nav[$key]=$b;Add-NGChild $nav $b
 }
 Add-NGCell $sidebar $nav 1 0
 $bottom=New-NGStack;Add-NGChild $bottom (New-NGText "v$NGVersion" 12 Muted $true);Add-NGChild $bottom (New-NGText (Get-NGText LocalOnly) 11 Muted)
 Add-NGCell $sidebar $bottom 2 0
 $sidebarBorder=[Windows.Controls.Border]::new()
 $sidebarBorder.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'Nav')
 $sidebarBorder.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,'Border')
 $sidebarBorder.BorderThickness=[Windows.Thickness]::new(0,0,1,0);$sidebarBorder.Child=$sidebar
 Add-NGCell $shell $sidebarBorder 0 0
 $main=New-NGGrid @('Auto','*','Auto') @('*');$main.Margin=[Windows.Thickness]::new(25,19,25,14)
 $header=New-NGGrid @('Auto') @('*','Auto')
 $labels=New-NGStack
 $app.Title=New-NGText '' 26 Ink $true;Add-NGChild $labels $app.Title
 $app.Subtitle=New-NGText '' 13 Muted;$app.Subtitle.Margin=[Windows.Thickness]::new(0,4,0,14);Add-NGChild $labels $app.Subtitle
 Add-NGCell $header $labels 0 0
 $health=New-NGStack;$health.Margin=[Windows.Thickness]::new(12,3,0,9)
 $app.Health=New-NGText (Get-NGText NotTested) 13 Good $true;$app.Health.TextAlignment='Right';Add-NGChild $health $app.Health
 $app.HealthNote=New-NGText '' 11 Muted;$app.HealthNote.TextAlignment='Right';Add-NGChild $health $app.HealthNote
 Add-NGCell $header $health 0 1;Add-NGCell $main $header 0 0
 $app.PageHost=[Windows.Controls.ContentControl]::new();$app.PageHost.HorizontalContentAlignment='Stretch';$app.PageHost.VerticalContentAlignment='Stretch'
 Add-NGCell $main $app.PageHost 1 0
 $app.Footer=New-NGText (Get-NGText SamplingNote) 11 Muted
 $app.Footer.Margin=[Windows.Thickness]::new(0,12,0,0);Add-NGCell $main $app.Footer 2 0
 Add-NGCell $shell $main 0 1
 $w.Content=$shell;$w.Title=(Get-NGText AppTitle)
}
function New-NGOverviewPage{
 $content=New-NGStack
 $cards=New-NGGrid @('Auto') @('*','*','*')
 $net=New-NGMetric (Get-NGText Network) (Get-NGText CurrentState)
 $google=New-NGMetric (Get-NGText Google) (Get-NGText GoogleLatency)
 $samples=New-NGMetric (Get-NGText Session) (Get-NGText HealthRatio)
 $samples.Panel.Margin=[Windows.Thickness]::new(0,0,0,10)
 Add-NGCell $cards $net.Panel 0 0;Add-NGCell $cards $google.Panel 0 1;Add-NGCell $cards $samples.Panel 0 2
 Add-NGChild $content $cards
 $details=New-NGStack;Add-NGChild $details (New-NGText (Get-NGText Details) 18 Ink $true)
 $keys=@('Proxy','Ordinary','Dns','Gateway','ProxyPort','ClashGui','ClashCore','Service','Controller','Tun','RuntimeTun','TunTrialBlocked','Failures','Recoveries')
 $g=New-NGGrid @('Auto','Auto','Auto','Auto','Auto','Auto','Auto') @('1.05*','1*','1.05*','1*');$g.Margin=[Windows.Thickness]::new(0,12,0,0)
 $values=@{}
 for($i=0;$i -lt $keys.Count;$i++){
  $r=[int][math]::Floor($i/2);$col=2*($i%2);$k=$keys[$i]
  $cap=New-NGText (Get-NGText $k) 12 Muted;$cap.Margin=[Windows.Thickness]::new(0,8,8,8)
  $v=New-NGText (Get-NGText NotTested) 13 Ink $true;$v.Margin=[Windows.Thickness]::new(0,8,12,8);$values[$k]=$v
  Add-NGCell $g $cap $r $col;Add-NGCell $g $v $r ($col+1)
 }
 Add-NGChild $details $g;Add-NGChild $content (New-NGBorder $details)
 $note=New-NGText (Get-NGText GoogleNote) 12 Muted;$note.Margin=[Windows.Thickness]::new(0,13,0,0);Add-NGChild $content $note
 return (New-NGPage (New-NGScroll $content) ([pscustomobject]@{Network=$net;Google=$google;Samples=$samples;Values=$values}))
}
function Read-NGSettingsDraft($view){
 if(-not $view){return $null}
 $ctx=$view.Tag;$values=@{};$numbers=@{}
 foreach($k in $ctx.Checks.Keys){$values[$k]=[bool]$ctx.Checks[$k].IsChecked}
 foreach($k in $ctx.Numbers.Keys){$numbers[$k]=[string]$ctx.Numbers[$k].Box.Text}
 return [pscustomobject]@{Mode=(Get-NGChoice $ctx.Mode);Checks=$values;Numbers=$numbers;Tab=$ctx.Tabs.SelectedIndex;RiskAck=[bool]$ctx.Risk.IsChecked;Hash=$ctx.Hash}
}
function Restore-NGSettingsDraft($view,$draft){
 if(-not $draft -or $draft.Hash -ne $view.Tag.Hash){return}
 $ctx=$view.Tag
 if($ctx.Mode.ContainsKey($draft.Mode)){$ctx.Mode[$draft.Mode].IsChecked=$true}
 foreach($k in $ctx.Checks.Keys){$ctx.Checks[$k].IsChecked=$draft.Checks[$k]}
 foreach($k in $ctx.Numbers.Keys){$ctx.Numbers[$k].Box.Text=$draft.Numbers[$k]}
 $ctx.Tabs.SelectedIndex=$draft.Tab;$ctx.Risk.IsChecked=$draft.RiskAck
}
function New-NGSettingsPage($app){
 $w=$app.Window;$c=$app.Snapshot.Config
 $main=New-NGGrid @('*','Auto','Auto') @('*')
 $tabs=[Windows.Controls.TabControl]::new()
 $personal=New-NGSettingsTab $tabs PreferencesTab
 $network=New-NGSettingsTab $tabs NetworkTab
 $recovery=New-NGSettingsTab $tabs PolicyTab
 $history=New-NGSettingsTab $tabs HistoryTab2
 Add-NGCell $main $tabs 0 0
 $checks=@{};$numbers=@{}
 Add-NGSettingHeading $personal Preferences
 $pnote=New-NGText (Get-NGText PersonalNote) 13 Muted;$pnote.Margin=[Windows.Thickness]::new(0,0,0,17);Add-NGChild $personal $pnote
 $langPanel=New-NGStack Horizontal
 $lang=New-NGChoice $langPanel ('language-'+[guid]::NewGuid().ToString('N')) @('auto','zh-CN','en-US') @((Get-NGText LanguageAuto),'简体中文','English') $app.PreferenceLanguage
 foreach($b in $lang.Values){$b.Add_Click({param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;Set-NGPersonalLanguage $a ([string]$sender.Tag)})}
 Add-NGSettingField $personal Language $langPanel
 $themePanel=New-NGStack Horizontal
 $theme=New-NGChoice $themePanel ('theme-'+[guid]::NewGuid().ToString('N')) @('system','light','dark') @((Get-NGText ThemeSystem),(Get-NGText ThemeLight),(Get-NGText ThemeDark)) $script:NGThemePreference
 foreach($b in $theme.Values){$b.Add_Click({param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;Set-NGPersonalTheme $a ([string]$sender.Tag)})}
 Add-NGSettingField $personal Theme $themePanel
 $notify=[Windows.Controls.CheckBox]::new();$notify.Content=New-NGText (Get-NGText EnableNotifications) 13 Ink;$notify.IsChecked=$app.Notifications
 $notify.Add_Click({param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;Set-NGPersonalNotifications $a ([bool]$sender.IsChecked)})
 Add-NGChild $personal $notify
 Add-NGSettingHeading $network GeneralSection
 $policyIntro=New-NGText (Get-NGText PolicyNote) 12 Muted;$policyIntro.Margin=[Windows.Thickness]::new(0,0,0,12);Add-NGChild $network $policyIntro
 $modePanel=New-NGStack Horizontal;$mode=New-NGChoice $modePanel ('mode-'+[guid]::NewGuid().ToString('N')) @('Monitor','SafeAuto') @((Get-NGModeLabel Monitor),(Get-NGModeLabel SafeAuto)) $c.Mode
 Add-NGSettingField $network Mode $modePanel
 Add-NGSettingNumber $network IntervalSec $c $numbers 15 300
 Add-NGSettingCheck $network EnableGoogleCheck $c $checks
 Add-NGSettingNumber $network GoogleIntervalSec $c $numbers 30 3600
 Add-NGSettingCheck $network AllowDirectDiagnostics $c $checks
 Add-NGSettingHeading $recovery SafeSection
 $recoveryIntro=New-NGText (Get-NGText PolicyNote) 12 Muted;$recoveryIntro.Margin=[Windows.Thickness]::new(0,0,0,12);Add-NGChild $recovery $recoveryIntro
 Add-NGSettingCheck $recovery AutoFlushDns $c $checks
 Add-NGSettingCheck $recovery AllowClashServiceStart $c $checks
 Add-NGSettingNumber $recovery FailThreshold $c $numbers 3 20
 Add-NGSettingNumber $recovery CooldownSec $c $numbers 60 3600
 Add-NGSettingNumber $recovery MinDnsFlushIntervalSec $c $numbers 900 86400
 Add-NGSettingHeading $recovery RiskSection Warn
 Add-NGChild $recovery (New-NGText (Get-NGText RiskHelp) 12 Warn)
 foreach($key in (Get-NGRiskFields)){Add-NGSettingCheck $recovery $key $c $checks -Risk}
 Add-NGSettingHeading $history HistorySection
 Add-NGSettingCheck $history EnableHistory $c $checks
 Add-NGSettingNumber $history HistoryIntervalSec $c $numbers 60 3600
 $hint=New-NGText (Get-NGText PolicyNote) 12 Muted;$hint.Margin=[Windows.Thickness]::new(0,11,0,6)
 Add-NGChild $history $hint
 $risk=[Windows.Controls.CheckBox]::new();$risk.Content=New-NGText (Get-NGText PolicyRiskAck) 12 Warn;$risk.Visibility='Collapsed';Add-NGCell $main $risk 1 0
 $actions=New-NGGrid @('Auto') @('*','Auto')
 $message=New-NGText '' 12 Muted;$message.Margin=[Windows.Thickness]::new(0,7,10,0)
 Add-NGCell $actions $message 0 0
 $buttons=New-NGStack Horizontal;$buttons.Margin=[Windows.Thickness]::new(0,9,0,0)
 $reload=New-NGButton $w (Get-NGText ReloadPolicy) {param($sender,$e)Reset-NGSettings ([Windows.Window]::GetWindow($sender).Tag)}
 $save=New-NGButton $w (Get-NGText ApplyPolicy) {param($sender,$e)Start-NGPolicyApply ([Windows.Window]::GetWindow($sender).Tag)} -Primary
 [Windows.Automation.AutomationProperties]::SetAutomationId($save,'NG.Policy.Apply')
 Add-NGChild $buttons $reload;Add-NGChild $buttons $save;Add-NGCell $actions $buttons 0 1;Add-NGCell $main $actions 2 0
 $ctx=[pscustomobject]@{Config=$c;Hash=$app.Snapshot.Hash;Checks=$checks;Numbers=$numbers;Mode=$mode;Language=$lang;Theme=$theme;Notifications=$notify;Risk=$risk;RiskKey='';Tabs=$tabs;Save=$save;Reload=$reload;Message=$message;ActionButtons=$buttons}
 $change={param($sender,$e)$a=[Windows.Window]::GetWindow($sender);if($a -and $a.Tag.Pages.ContainsKey('Settings')){$a.Tag.PolicyMessage='';Update-NGSettingsState $a.Tag}}
 foreach($b in @($checks.Values)+@($mode.Values)+@($risk)){$b.Add_Click($change)}
 foreach($n in $numbers.Values){$n.Box.Add_TextChanged($change)}
 $tabs.Add_SelectionChanged({param($sender,$e)if([object]::ReferenceEquals($sender,$e.OriginalSource)){$w=[Windows.Window]::GetWindow($sender);if($w -and $w.Tag.Pages.ContainsKey('Settings')){Update-NGSettingsState $w.Tag}}})
 return (New-NGPage $main $ctx)
}
function Get-NGSettingsValues($ctx){
 $request=Get-NGPolicy $ctx.Config;$request.Mode=Get-NGChoice $ctx.Mode
 foreach($k in $ctx.Checks.Keys){$request.$k=[bool]$ctx.Checks[$k].IsChecked}
 foreach($k in $ctx.Numbers.Keys){
  $entry=$ctx.Numbers[$k];$n=0
  if(-not [int]::TryParse($entry.Box.Text,[ref]$n) -or $n -lt $entry.Min -or $n -gt $entry.Max){throw 'Invalid numeric setting'}
  $request.$k=$n
 }
 return (Merge-NGPolicy $ctx.Config $request)
}
function Update-NGSettingsState($app){
 if(-not $app.Pages.ContainsKey('Settings')){return}
 $ctx=$app.Pages.Settings.Tag
 $ctx.Tabs.IsEnabled=($null -eq $app.ApplyJob);$ctx.Reload.IsEnabled=($null -eq $app.ApplyJob)
 if($app.ApplyJob){$ctx.ActionButtons.Visibility='Visible';$ctx.Save.IsEnabled=$false;$ctx.Message.Text=Get-NGText PolicyApplying;Set-NGForeground $ctx.Message Accent;return}
 $ctx.Save.IsEnabled=$false
 try{
  $next=Get-NGSettingsValues $ctx
  $changes=@(Get-NGPolicyChanges $ctx.Config $next)
  $risks=@(Get-NGNewRisks $ctx.Config $next|Sort-Object)
  $riskKey=$risks -join ','
  if($riskKey -ne $ctx.RiskKey){$ctx.Risk.IsChecked=$false;$ctx.RiskKey=$riskKey}
  $ctx.Risk.Visibility='Collapsed';if($risks.Count -gt 0){$ctx.Risk.Visibility='Visible'}
  $ctx.Save.IsEnabled=($changes.Count -gt 0 -and ($risks.Count -eq 0 -or $ctx.Risk.IsChecked))
  $ctx.ActionButtons.Visibility='Visible'
  if($ctx.Tabs.SelectedIndex -eq 0 -and $changes.Count -eq 0 -and -not $app.PolicyMessage){$ctx.ActionButtons.Visibility='Collapsed'}
  $msg='PolicyClean';$color='Muted'
  if($changes.Count -gt 0){$msg='PolicyDirty';$color='Warn'}
  if($risks.Count -gt 0 -and -not $ctx.Risk.IsChecked){$msg='PolicyNeedsAck';$color='Warn'}
  if($app.PolicyMessage){$msg=$app.PolicyMessage;$color=$app.PolicyMessageColor}
  $ctx.Message.Text=Get-NGText $msg;Set-NGForeground $ctx.Message $color
 }catch{
  $ctx.ActionButtons.Visibility='Visible';$ctx.Risk.Visibility='Collapsed';$ctx.Message.Text=Get-NGText PolicyInvalid;Set-NGForeground $ctx.Message Bad
 }
}
function Reset-NGSettings($app,[switch]$KeepMessage){
 if($app.ApplyJob){return}
 if(-not $app.Test){
  try{$app.Snapshot=Read-NGConfigSnapshot $configPath}catch{$app.PolicyMessage='PolicyNotReady';$app.PolicyMessageColor='Bad';Update-NGSettingsState $app;return}
 }
 if(-not $KeepMessage){$app.PolicyMessage='';$app.PolicyMessageColor='Muted'}
 if($app.Current -eq 'Settings'){$app.PageHost.Content=$null}
 $app.Pages.Remove('Settings')
 if($app.Current -eq 'Settings'){Set-NGPage $app Settings}
}
function Set-NGPersonalLanguage($app,[string]$language){
 if($language -notin @('auto','zh-CN','en-US') -or $language -eq $app.PreferenceLanguage){return}
 if($app.ApplyJob){return}
 try{if($app.Test){$app.TestPreferences['Language']=$language}else{Save-NGPreference Language $language}}catch{$app.PolicyMessage='PrefFailed';$app.PolicyMessageColor='Bad';Update-NGSettingsState $app;return}
 $draft=$null;if($app.Pages.ContainsKey('Settings')){$draft=Read-NGSettingsDraft $app.Pages.Settings}
 $selected=$app.Current;$app.PreferenceLanguage=$language;Set-NGLanguage $language
 Build-NGWorkspace $app
 if($draft){$app.Pages.Settings=New-NGSettingsPage $app;Restore-NGSettingsDraft $app.Pages.Settings $draft}
 Set-NGPage $app $selected
 if($app.MenuChanged){& $app.MenuChanged}
}
function Set-NGPersonalTheme($app,[string]$theme){
 if($theme -notin @('system','light','dark')){return}
 try{if($app.Test){$app.TestPreferences['Theme']=$theme}else{Save-NGPreference Theme $theme}}catch{$app.PolicyMessage='PrefFailed';$app.PolicyMessageColor='Bad';Update-NGSettingsState $app;return}
 $script:NGThemePreference=$theme;$script:NGThemeEffective=Resolve-NGTheme $theme
 Set-NGThemeResources $app.Window $script:NGThemeEffective
}
function Set-NGPersonalNotifications($app,[bool]$value){
 try{if($app.Test){$app.TestPreferences['Notifications']=$value}else{Save-NGPreference Notifications $value};$app.Notifications=$value}
 catch{$app.PolicyMessage='PrefFailed';$app.PolicyMessageColor='Bad';Update-NGSettingsState $app}
}
function Start-NGPolicyApply($app){
 if($app.ApplyJob -or -not $app.Pages.ContainsKey('Settings')){return}
 $ctx=$app.Pages.Settings.Tag;$app.PolicyMessage=''
 Update-NGSettingsState $app
 if(-not $ctx.Save.IsEnabled){return}
 try{$next=Get-NGSettingsValues $ctx}catch{Update-NGSettingsState $app;return}
 if($app.Test){$app.TestApplyRequests++;return}
 # Check the current revision before presenting the UAC prompt.
 try{if((Read-NGConfigSnapshot $configPath).Hash -ne $ctx.Hash){$app.PolicyMessage='PolicyStale';$app.PolicyMessageColor='Warn';Update-NGSettingsState $app;return}}catch{$app.PolicyMessage='PolicyNotReady';$app.PolicyMessageColor='Bad';Update-NGSettingsState $app;return}
 $payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(((Get-NGPolicy $next)|ConvertTo-Json -Compress)))
 $helper=Join-Path $root 'apply-settings.ps1'
 $exe=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $arguments='-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "'+$helper+'" -ExpectedHash '+$ctx.Hash+' -Payload '+$payload
 if($ctx.Risk.IsChecked){$arguments+=' -RiskAcknowledged'}
 $ctx.Save.IsEnabled=$false
 try{
  $app.ApplyJob=Start-Process -FilePath $exe -ArgumentList $arguments -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop
 }catch{
  $code=0;try{$code=$_.Exception.NativeErrorCode}catch{}
  $app.PolicyMessage='PolicyFailed';$app.PolicyMessageColor='Bad'
  if($code -eq 1223){$app.PolicyMessage='PolicyCancelled';$app.PolicyMessageColor='Muted'}
 }
 Update-NGSettingsState $app
}
function Complete-NGPolicyApply($app){
 if(-not $app.ApplyJob -or -not $app.ApplyJob.HasExited){return}
 $process=$app.ApplyJob;$code=$process.ExitCode;$process.Dispose();$app.ApplyJob=$null
 $msg='PolicyFailed';$color='Bad'
 switch($code){
  0 {$msg='PolicySaved';$color='Good'}
  3 {$msg='PolicySavedStopped';$color='Good'}
  10 {$msg='PolicyStale';$color='Warn'}
  11 {$msg='PolicyInvalid';$color='Bad'}
  12 {$msg='PolicyNeedsAck';$color='Warn'}
  13 {$msg='PolicyBusy';$color='Warn'}
  14 {$msg='PolicyRollback';$color='Warn'}
 }
 $app.PolicyMessage=$msg;$app.PolicyMessageColor=$color
 if($code -in @(0,3)){
  try{$app.Snapshot=Read-NGConfigSnapshot $configPath}catch{$app.PolicyMessage='PolicyNotReady';$app.PolicyMessageColor='Bad'}
  Reset-NGSettings $app -KeepMessage
 }else{Update-NGSettingsState $app}
}
function New-NGToolPage($app,[string]$kind){
 $w=$app.Window
 $main=New-NGGrid @('Auto','Auto','*','Auto') @('*')
 $actions=New-NGStack Horizontal
 $runKey='RunDiagnostics';$idle='IdleDiagnostic'
 if($kind -eq 'Updates'){$runKey='RunUpdateCheck';$idle='IdleUpdate'}
 $run=New-NGButton $w (Get-NGText $runKey) {param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;Start-NGToolJob $a ([string]$sender.Tag)} -Primary;$run.Tag=$kind
 $copy=New-NGButton $w (Get-NGText CopyJson) {param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;$v=$a.Pages[$sender.Tag].Tag;if($v.Raw){try{[Windows.Clipboard]::SetText($v.Raw)}catch{}}};$copy.Tag=$kind;$copy.IsEnabled=$false
 $open=New-NGButton $w (Get-NGText UpdateOpen) {param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;$url=$a.Pages.Updates.Tag.ReleaseUrl;if($url -match '^https://github\.com/haohaomin/NetworkGuard/releases/tag/v[0-9]+(?:\.[0-9]+){2}(?:-rc\.[0-9]+)?$'){Start-Process $url}}
 $open.IsEnabled=$false;if($kind -ne 'Updates'){$open.Visibility='Collapsed'}
 Add-NGChild $actions $run;Add-NGChild $actions $copy;Add-NGChild $actions $open;Add-NGCell $main $actions 0 0
 $summary=New-NGText (Get-NGText $idle) 13 Muted;$summary.Margin=[Windows.Thickness]::new(0,7,0,12);Add-NGCell $main $summary 1 0
 $fields=@('Target','Route','Result','Http','Latency','Reason');$widths=@('1.5*','1.1*','1*','.7*','.8*','1.3*')
 if($kind -eq 'Updates'){$fields=@('Target','Result');$widths=@('1*','2*')}
 $table=New-NGStack;$hdr=New-NGGrid @('Auto') $widths
 for($i=0;$i -lt $fields.Count;$i++){$t=New-NGText (Get-NGText $fields[$i]) 12 Muted $true;$t.Margin=[Windows.Thickness]::new(4,8,4,8);Add-NGCell $hdr $t 0 $i}
 Add-NGChild $table (New-NGBorder $hdr Surface2 2 8)
 $list=New-NGStack;Add-NGChild $table $list;Add-NGCell $main (New-NGBorder (New-NGScroll $table) Surface 10 12) 2 0
 $note='PrivacyNote';if($kind -eq 'Updates'){$note='UpdateNote'}
 $n=New-NGText (Get-NGText $note) 12 Muted;$n.Margin=[Windows.Thickness]::new(0,10,0,0);Add-NGCell $main $n 3 0
 return (New-NGPage $main ([pscustomobject]@{Kind=$kind;Summary=$summary;Rows=$list;Widths=$widths;Note=$n;Copy=$copy;Open=$open;Run=$run;Raw='';ReleaseUrl='';RowCount=0}))
}
function New-NGHistoryPage($app){
 $w=$app.Window;$main=New-NGGrid @('Auto','Auto','*') @('*')
 $bar=New-NGGrid @('Auto') @('*','Auto')
 $period=New-NGStack Horizontal
 $choices=New-NGChoice $period ('period-'+[guid]::NewGuid().ToString('N')) @('7','30','90') @((Get-NGText Period7),(Get-NGText Period30),(Get-NGText Period90)) ([string]$app.HistoryDays)
 foreach($b in $choices.Values){$b.Add_Click({param($sender,$e)$a=[Windows.Window]::GetWindow($sender).Tag;if(-not $a.Jobs.ContainsKey('History')){$a.HistoryDays=[int]$sender.Tag;Start-NGToolJob $a History}})}
 Add-NGCell $bar $period 0 0
 $buttons=New-NGStack Horizontal
 $refresh=New-NGButton $w (Get-NGText Refresh) {param($sender,$e)Start-NGToolJob ([Windows.Window]::GetWindow($sender).Tag) History}
 $export=New-NGButton $w (Get-NGText ExportReport) {param($sender,$e)Export-NGWorkspaceHistory ([Windows.Window]::GetWindow($sender).Tag)} -Primary
 Add-NGChild $buttons $refresh;Add-NGChild $buttons $export;Add-NGCell $bar $buttons 0 1;Add-NGCell $main $bar 0 0
 $summary=New-NGText (Get-NGText Checking) 13 Muted;$summary.Margin=[Windows.Thickness]::new(0,8,0,12);Add-NGCell $main $summary 1 0
 $content=New-NGStack
 $cards=New-NGGrid @('Auto') @('*','*','*')
 $count=New-NGMetric (Get-NGText ReportSamples) ((Get-NGText ReportPeriod) -f $app.HistoryDays)
 $health=New-NGMetric (Get-NGText ReportHealthy) (Get-NGText HealthRatio)
 $recover=New-NGMetric (Get-NGText ReportRecoveries) (Get-NGText RecentEvents);$recover.Panel.Margin=[Windows.Thickness]::new(0,0,0,10)
 Add-NGCell $cards $count.Panel 0 0;Add-NGCell $cards $health.Panel 0 1;Add-NGCell $cards $recover.Panel 0 2;Add-NGChild $content $cards
 $trend=New-NGStack;Add-NGChild $trend (New-NGText (Get-NGText ReportTrend) 17 Ink $true)
 $trendRows=New-NGStack;$trendRows.Margin=[Windows.Thickness]::new(0,10,0,0);Add-NGChild $trend $trendRows
 $trendCard=New-NGBorder $trend;$trendCard.Margin=[Windows.Thickness]::new(0,0,0,10);Add-NGChild $content $trendCard
 $timeline=New-NGStack;Add-NGChild $timeline (New-NGText (Get-NGText ReportTimeline) 17 Ink $true)
 $eventRows=New-NGStack;$eventRows.Margin=[Windows.Thickness]::new(0,9,0,0);Add-NGChild $timeline $eventRows;Add-NGChild $content (New-NGBorder $timeline)
 Add-NGCell $main (New-NGScroll $content) 2 0
 return (New-NGPage $main ([pscustomobject]@{Kind='History';Summary=$summary;Run=$refresh;Export=$export;Period=$choices;Count=$count;Health=$health;Recover=$recover;Trend=$trendRows;Events=$eventRows}))
}
function Set-NGHistoryResult($page,$result,[int]$days){
 $ctx=$page.Tag;$ctx.Summary.Text=(Get-NGText ReportPeriod) -f $days;Set-NGForeground $ctx.Summary Muted
 $ctx.Count.Value.Text=[string]$result.SampleCount;$ctx.Count.Note.Text=(Get-NGText ReportPeriod) -f $days
 $ctx.Health.Value.Text='--';if($null -ne $result.HealthySamplePercent){$ctx.Health.Value.Text=([string]$result.HealthySamplePercent)+'%';Set-NGForeground $ctx.Health.Value Good}
 $ctx.Recover.Value.Text=[string]$result.RecoveryEvents
 $ctx.Trend.Children.Clear();$ctx.Events.Children.Clear()
 foreach($day in @($result.Daily)){
  if(-not $day){continue}
  $g=New-NGGrid @('Auto') @('108','*','90')
  $d=New-NGText ([string]$day.Date) 12 Muted;$d.Margin=[Windows.Thickness]::new(0,8,8,8);Add-NGCell $g $d 0 0
  $progress=[Windows.Controls.ProgressBar]::new();$progress.Minimum=0;$progress.Maximum=100;$progress.Value=[double]$day.HealthySamplePercent;$progress.Height=10;$progress.VerticalAlignment='Center';$progress.Margin=[Windows.Thickness]::new(0,0,12,0)
  $progress.SetResourceReference([Windows.Controls.Control]::ForegroundProperty,'Good');$progress.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,'Surface2');Add-NGCell $g $progress 0 1
  $v=New-NGText (([string]$day.HealthySamplePercent)+'% · '+$day.Samples) 12 Ink;$v.TextAlignment='Right';Add-NGCell $g $v 0 2;Add-NGChild $ctx.Trend $g
 }
 foreach($event in @($result.RecentEvents|Select-Object -Last 30|Sort-Object Time -Descending)){
  if(-not $event){continue}
  $g=New-NGGrid @('Auto') @('145','*')
  $time=New-NGText (Format-NGTime $event.Time) 12 Muted;$time.Margin=[Windows.Thickness]::new(0,8,10,8);Add-NGCell $g $time 0 0
  $label=New-NGText ((Get-NGText ('Type_'+$event.Type))+'  ·  '+(Get-NGStateLabel $event.Code)) 13 Ink;$label.Margin=[Windows.Thickness]::new(0,8,0,8);Add-NGCell $g $label 0 1;Add-NGChild $ctx.Events $g
 }
 if($ctx.Trend.Children.Count -eq 0){Add-NGChild $ctx.Trend (New-NGText (Get-NGText HistoryEmpty) 13 Muted)}
 if($ctx.Events.Children.Count -eq 0){Add-NGChild $ctx.Events (New-NGText (Get-NGText ReportEmpty) 13 Muted)}
}
function Update-NGToolPage($app,[string]$kind){
 if(-not $app.Pages.ContainsKey($kind)){return}
 $view=$app.Pages[$kind];$ctx=$view.Tag;$busy=$app.Jobs.ContainsKey($kind)
 if($app.Results.ContainsKey($kind)){
  $entry=$app.Results[$kind]
  if($kind -eq 'History'){Set-NGHistoryResult $view $entry.Data $entry.Days}
  else{Set-NGToolResult $view $entry.Data $entry.Raw}
 }
 $ctx.Run.IsEnabled=-not $busy
 if($kind -eq 'History'){
  foreach($b in $ctx.Period.Values){$b.IsEnabled=-not $busy}
  $ctx.Export.IsEnabled=(-not $app.Jobs.ContainsKey('Export'))
 }
 if($busy){$ctx.Summary.Text=Get-NGText RunningCheck;Set-NGForeground $ctx.Summary Accent}
 elseif($app.Errors.ContainsKey($kind)){$ctx.Summary.Text=Get-NGText $app.Errors[$kind];Set-NGForeground $ctx.Summary Bad}
}
function Start-NGToolJob($app,[string]$kind,[string]$output=''){
 if($kind -notin @('History','Diagnostics','Updates','Export') -or $app.Jobs.ContainsKey($kind)){return}
 if($app.Test){$app.TestToolRequests++;return}
 $file='guard.ps1';$args='-Diagnose'
 switch($kind){
  History {$file='report.ps1';$args='-Json -Days '+$app.HistoryDays}
  Updates {$file='update.ps1';$args='-IncludePreview'}
  Export {
   if(-not [IO.Path]::IsPathRooted($output) -or $output -match '"'){return}
   $file='report.ps1';$args='-Days '+$app.HistoryDays+' -Language '+(Get-NGLanguage)+' -OutputPath "'+$output+'"'
  }
 }
 $target=$kind;if($kind -eq 'Export'){$target='History'}
 $app.Errors.Remove($target)
 try{
  $info=New-Object Diagnostics.ProcessStartInfo
  $info.FileName=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $info.Arguments='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "'+(Join-Path $root $file)+'" '+$args
  $info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
  $p=New-Object Diagnostics.Process;$p.StartInfo=$info
  if(-not $p.Start()){throw 'Process did not start'}
  $app.Jobs[$kind]=[pscustomobject]@{Process=$p;Out=$p.StandardOutput.ReadToEndAsync();Err=$p.StandardError.ReadToEndAsync();Days=$app.HistoryDays;Output=$output;Started=[datetime]::UtcNow}
 }catch{$app.Errors[$target]='ToolFailed'}
 Update-NGToolPage $app $target
}
function Export-NGWorkspaceHistory($app){
 if($app.Jobs.ContainsKey('Export') -or $app.Test){return}
 $dialog=New-Object Microsoft.Win32.SaveFileDialog
 $dialog.Filter='HTML (*.html)|*.html';$dialog.DefaultExt='.html';$dialog.AddExtension=$true
 $dialog.FileName='NetworkGuard-'+(Get-Date -Format 'yyyyMMdd')+'.html'
 if($dialog.ShowDialog($app.Window) -eq $true){Start-NGToolJob $app Export $dialog.FileName}
}
function Complete-NGToolJobs($app){
 foreach($kind in @($app.Jobs.Keys)){
  $j=$app.Jobs[$kind];$p=$j.Process
  $target=$kind;if($kind -eq 'Export'){$target='History'}
  try{
   if(-not $p.HasExited -and ([datetime]::UtcNow-$j.Started).TotalSeconds -gt 120){$p.Kill();throw 'Tool timed out'}
   if(-not $p.HasExited){continue}
   $raw=$j.Out.GetAwaiter().GetResult();$null=$j.Err.GetAwaiter().GetResult()
   if($p.ExitCode -ne 0){throw 'Tool failed'}
   if($kind -eq 'Export'){
    $app.Errors.Remove($target);$app.Jobs.Remove($kind);Update-NGToolPage $app $target
    if($app.Pages.ContainsKey('History')){$app.Pages.History.Tag.Summary.Text=(Get-NGText ExportSaved)+': '+$j.Output;Set-NGForeground $app.Pages.History.Tag.Summary Good}
   }else{
    $data=$raw|ConvertFrom-Json
    $app.Results[$kind]=[pscustomobject]@{Data=$data;Raw=$raw;Days=$j.Days}
    $app.Errors.Remove($target);$app.Jobs.Remove($kind);Update-NGToolPage $app $target
   }
   $p.Dispose()
  }catch{
   $app.Jobs.Remove($kind);$app.Errors[$target]='ToolFailed'
   try{if(-not $p.HasExited){$p.Kill()};$p.Dispose()}catch{}
   Update-NGToolPage $app $target
  }
 }
}
function Stop-NGToolJobs($app){
 foreach($j in @($app.Jobs.Values)){try{if(-not $j.Process.HasExited){$j.Process.Kill()};$j.Process.Dispose()}catch{}}
 $app.Jobs.Clear()
}
function Set-NGPage($app,[string]$kind){
 if($kind -notin @('Overview','Settings','History','Diagnostics','Updates')){return}
 if(-not $app.Pages.ContainsKey($kind)){
  $view=switch($kind){
   Overview {New-NGOverviewPage}
   Settings {New-NGSettingsPage $app}
   History {New-NGHistoryPage $app}
   default {New-NGToolPage $app $kind}
  }
  $app.Pages[$kind]=$view
 }
 $app.Current=$kind
 $app.PageHost.Content=$null;$app.PageHost.Content=$app.Pages[$kind].Content
 foreach($key in $app.Nav.Keys){
  $b=$app.Nav[$key]
  if($key -eq $kind){$b.Style=$app.Window.Resources['PrimaryButton']}
  else{$b.ClearValue([Windows.FrameworkElement]::StyleProperty);$b.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,'Nav');$b.SetResourceReference([Windows.Controls.Control]::BorderBrushProperty,'Nav')}
  if($key -eq $kind){$b.ClearValue([Windows.Controls.Control]::BackgroundProperty);$b.ClearValue([Windows.Controls.Control]::BorderBrushProperty)}
 }
 $app.Title.Text=Get-NGText ('Shell'+$kind);$app.Subtitle.Text=Get-NGText ('Shell'+$kind+'Desc')
 if($kind -eq 'Settings'){Update-NGSettingsState $app}
 if($kind -eq 'History' -and -not $app.Results.ContainsKey('History') -and -not $app.Jobs.ContainsKey('History') -and -not $app.Errors.ContainsKey('History')){Start-NGToolJob $app History}
 if($kind -in @('History','Diagnostics','Updates')){Update-NGToolPage $app $kind}
 Update-NGWorkspaceHealth $app $app.Status $app.Display
}
function Update-NGWorkspaceHealth($app,$s,[string]$display){
 $app.Status=$s;$app.Display=$display
 $app.Health.Text=Get-NGStateLabel $display
 $co='Warn';if($display -like 'HEALTHY_*'){$co='Good'}
 Set-NGForeground $app.Health $co
 $app.HealthNote.Text=Get-NGText NotTested
 if($s){$app.HealthNote.Text=(Get-NGText LastCheck)+' '+(Format-NGTime (Get-NGValue $s Time))}
 if($s -and (Get-NGValue $s ConfigRejected $false)){$app.Footer.Text=Get-NGText PolicyRejected;Set-NGForeground $app.Footer Warn}
 else{$app.Footer.Text=Get-NGText SamplingNote;Set-NGForeground $app.Footer Muted}
 if($app.Pages.ContainsKey('Overview')){Update-NGDashboard $app.Pages.Overview $s $app.Snapshot.Config $display}
}
