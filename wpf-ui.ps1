# WPF presentation layer; the elevated watchdog remains independent.
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Xaml
$script:NGThemePreference='system'
$script:NGThemeEffective='light'
$script:NGThemes=@{
 light=@{Bg='#F3F6FA';Surface='#FFFFFF';Surface2='#EAF0F7';Ink='#142B42';Muted='#526A80';Border='#D8E2EC';Accent='#1768AA';AccentInk='#FFFFFF';Good='#147653';Warn='#A35D10';Bad='#AE353D';Nav='#173B5E';NavInk='#FFFFFF';Focus='#2279C5'}
 dark=@{Bg='#101820';Surface='#192632';Surface2='#233545';Ink='#EAF1F7';Muted='#AEC0D0';Border='#384C5D';Accent='#79B9F4';AccentInk='#102237';Good='#72DBA6';Warn='#F2BF78';Bad='#FF979C';Nav='#0C131B';NavInk='#EAF1F7';Focus='#79B9F4'}
}
function Read-NGTheme {
 try {
  $p=Get-ItemProperty -LiteralPath 'HKCU:\Software\NetworkGuard' -Name Theme -ErrorAction Stop
  if($p.Theme -cin @('system','light','dark')){return [string]$p.Theme}
 }catch{}
 return 'system'
}
function Save-NGTheme([string]$theme){
 if($theme -cnotin @('system','light','dark')){throw 'Invalid theme'}
 $k='HKCU:\Software\NetworkGuard'
 if(-not (Test-Path -LiteralPath $k)){New-Item -Path $k -Force|Out-Null}
 New-ItemProperty -LiteralPath $k -Name Theme -Value $theme -PropertyType String -Force|Out-Null
}
function Resolve-NGTheme([string]$theme='system',[Nullable[bool]]$SystemLight=$null,[switch]$IgnoreHighContrast){
 if(-not $IgnoreHighContrast -and [Windows.SystemParameters]::HighContrast){return 'highcontrast'}
 if($theme -in @('light','dark')){return $theme}
 if($null -eq $SystemLight){
  try{$p=Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction Stop;$SystemLight=([int]$p.AppsUseLightTheme -ne 0)}catch{$SystemLight=$true}
 }
 if($SystemLight){return 'light'};return 'dark'
}
function Get-NGBrush([string]$hex){return [Windows.Media.BrushConverter]::new().ConvertFromString($hex)}
function Set-NGThemeResources($window,[string]$theme){
 $colors=$script:NGThemes[$theme]
 if($theme -eq 'highcontrast'){
  $sys=[Windows.SystemColors]
  $colors=@{Bg=$sys::WindowColor;Surface=$sys::WindowColor;Surface2=$sys::ControlColor;Ink=$sys::WindowTextColor;Muted=$sys::WindowTextColor;Border=$sys::WindowTextColor;Accent=$sys::HighlightColor;AccentInk=$sys::HighlightTextColor;Good=$sys::WindowTextColor;Warn=$sys::WindowTextColor;Bad=$sys::WindowTextColor;Nav=$sys::WindowColor;NavInk=$sys::WindowTextColor;Focus=$sys::HighlightColor}
 }
 foreach($key in $colors.Keys){$window.Resources[$key]=Get-NGBrush ([string]$colors[$key])}
}
function New-NGWpfWindow([string]$title,[double]$width=1000,[double]$height=690){
 $xaml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" WindowStartupLocation="CenterScreen" FontFamily="Segoe UI, Microsoft YaHei UI" FontSize="14" UseLayoutRounding="True" SnapsToDevicePixels="True" Background="{DynamicResource Bg}" Foreground="{DynamicResource Ink}">
 <Window.Resources>
  <SolidColorBrush x:Key="Bg" Color="#F3F6FA"/><SolidColorBrush x:Key="Surface" Color="#FFFFFF"/><SolidColorBrush x:Key="Surface2" Color="#EAF0F7"/><SolidColorBrush x:Key="Ink" Color="#142B42"/><SolidColorBrush x:Key="Muted" Color="#526A80"/><SolidColorBrush x:Key="Border" Color="#D8E2EC"/><SolidColorBrush x:Key="Accent" Color="#1768AA"/><SolidColorBrush x:Key="AccentInk" Color="#FFFFFF"/><SolidColorBrush x:Key="Good" Color="#147653"/><SolidColorBrush x:Key="Warn" Color="#A35D10"/><SolidColorBrush x:Key="Bad" Color="#AE353D"/><SolidColorBrush x:Key="Nav" Color="#173B5E"/><SolidColorBrush x:Key="NavInk" Color="#FFFFFF"/><SolidColorBrush x:Key="Focus" Color="#2279C5"/>
  <Style TargetType="{x:Type TextBlock}"><Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="TextWrapping" Value="Wrap"/></Style>
  <Style TargetType="{x:Type Button}">
   <Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="Background" Value="{DynamicResource Surface2}"/><Setter Property="BorderBrush" Value="{DynamicResource Border}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="14,10"/><Setter Property="Margin" Value="0,0,8,6"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="Shell" CornerRadius="8" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Shell" Property="Opacity" Value=".82"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Shell" Property="BorderBrush" Value="{DynamicResource Focus}"/><Setter TargetName="Shell" Property="BorderThickness" Value="2"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="Shell" Property="Opacity" Value=".45"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style x:Key="PrimaryButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}"><Setter Property="Background" Value="{DynamicResource Accent}"/><Setter Property="BorderBrush" Value="{DynamicResource Accent}"/><Setter Property="Foreground" Value="{DynamicResource AccentInk}"/></Style>
  <Style TargetType="{x:Type RadioButton}">
   <Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="Background" Value="{DynamicResource Surface2}"/><Setter Property="Margin" Value="0,0,6,6"/><Setter Property="Padding" Value="11,8"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RadioButton"><Border x:Name="Shell" CornerRadius="8" Background="{TemplateBinding Background}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center"/></Border><ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="Shell" Property="Background" Value="{DynamicResource Accent}"/><Setter Property="Foreground" Value="{DynamicResource AccentInk}"/><Setter TargetName="Shell" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Shell" Property="BorderBrush" Value="{DynamicResource Focus}"/><Setter TargetName="Shell" Property="BorderThickness" Value="2"/></Trigger><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Shell" Property="Opacity" Value=".8"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType="{x:Type CheckBox}">
   <Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="Margin" Value="0,6,0,9"/><Setter Property="Cursor" Value="Hand"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox"><StackPanel Orientation="Horizontal"><Border x:Name="Check" Width="20" Height="20" Margin="0,0,10,0" CornerRadius="5" BorderThickness="1" BorderBrush="{DynamicResource Border}" Background="{DynamicResource Surface2}"><Path x:Name="Tick" Data="M 4,10 L 8,14 L 15,6" Stroke="{DynamicResource AccentInk}" StrokeThickness="2" Visibility="Collapsed"/></Border><ContentPresenter VerticalAlignment="Center"/></StackPanel><ControlTemplate.Triggers><Trigger Property="IsChecked" Value="True"><Setter TargetName="Check" Property="Background" Value="{DynamicResource Accent}"/><Setter TargetName="Check" Property="BorderBrush" Value="{DynamicResource Accent}"/><Setter TargetName="Tick" Property="Visibility" Value="Visible"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Check" Property="BorderBrush" Value="{DynamicResource Focus}"/><Setter TargetName="Check" Property="BorderThickness" Value="2"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value=".5"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType="{x:Type TextBox}">
   <Setter Property="Background" Value="{DynamicResource Surface2}"/><Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="CaretBrush" Value="{DynamicResource Ink}"/><Setter Property="BorderBrush" Value="{DynamicResource Border}"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="9,6"/><Setter Property="VerticalContentAlignment" Value="Center"/>
   <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox"><Border x:Name="Shell" CornerRadius="7" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}"><ScrollViewer x:Name="PART_ContentHost"/></Border><ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Shell" Property="BorderBrush" Value="{DynamicResource Focus}"/><Setter TargetName="Shell" Property="BorderThickness" Value="2"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter>
  </Style>
  <Style TargetType="{x:Type TabControl}"><Setter Property="Background" Value="{DynamicResource Surface}"/><Setter Property="BorderBrush" Value="{DynamicResource Border}"/><Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TabControl"><Grid><Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions><TabPanel Grid.Row="0" IsItemsHost="True" Margin="0,0,0,8"/><Border Grid.Row="1" CornerRadius="10" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" Padding="14"><ContentPresenter ContentSource="SelectedContent"/></Border></Grid></ControlTemplate></Setter.Value></Setter></Style>
  <Style TargetType="{x:Type TabItem}"><Setter Property="Foreground" Value="{DynamicResource Ink}"/><Setter Property="Padding" Value="15,10"/><Setter Property="Margin" Value="0,0,6,0"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TabItem"><Border x:Name="Shell" CornerRadius="8" Background="{DynamicResource Surface2}" BorderBrush="{DynamicResource Border}" BorderThickness="1" Padding="{TemplateBinding Padding}"><ContentPresenter ContentSource="Header" HorizontalAlignment="Center"/></Border><ControlTemplate.Triggers><Trigger Property="IsSelected" Value="True"><Setter TargetName="Shell" Property="Background" Value="{DynamicResource Accent}"/><Setter Property="Foreground" Value="{DynamicResource AccentInk}"/></Trigger><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Shell" Property="BorderBrush" Value="{DynamicResource Focus}"/><Setter TargetName="Shell" Property="BorderThickness" Value="2"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
 </Window.Resources>
</Window>
'@
 $w=[Windows.Markup.XamlReader]::Parse($xaml)
 $w.Title=$title;$w.Width=$width;$w.Height=$height;$w.MinWidth=[math]::Min($width,800);$w.MinHeight=[math]::Min($height,540)
 $area=[Windows.SystemParameters]::WorkArea
 if($area.Width -gt 0){$w.Width=[math]::Min($width,$area.Width-30);$w.MinWidth=[math]::Min($w.MinWidth,$w.Width)}
 if($area.Height -gt 0){$w.Height=[math]::Min($height,$area.Height-30);$w.MinHeight=[math]::Min($w.MinHeight,$w.Height)}
 Set-NGThemeResources $w $script:NGThemeEffective
 return $w
}
function Set-NGForeground($control,[string]$key){$control.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty,$key)}
function New-NGText([string]$value,[double]$size=14,[string]$color='Ink',[bool]$bold=$false){
 $t=[Windows.Controls.TextBlock]::new();$t.Text=$value;$t.FontSize=$size;$t.TextWrapping='Wrap';$t.VerticalAlignment='Center';Set-NGForeground $t $color
 if($bold){$t.FontWeight=[Windows.FontWeights]::SemiBold};return $t
}
function New-NGStack([string]$orientation='Vertical'){
 $s=[Windows.Controls.StackPanel]::new();$s.Orientation=[Windows.Controls.Orientation]$orientation;return $s
}
function Add-NGChild($parent,$child){[void]$parent.Children.Add($child)}
function New-NGGrid([string[]]$rows,[string[]]$cols){
 $g=[Windows.Controls.Grid]::new();$converter=[Windows.GridLengthConverter]::new()
 foreach($r in $rows){$x=[Windows.Controls.RowDefinition]::new();$x.Height=$converter.ConvertFromString($r);[void]$g.RowDefinitions.Add($x)}
 foreach($c in $cols){$x=[Windows.Controls.ColumnDefinition]::new();$x.Width=$converter.ConvertFromString($c);[void]$g.ColumnDefinitions.Add($x)}
 return $g
}
function Add-NGCell($grid,$child,[int]$row,[int]$column,[int]$colspan=1,[int]$rowspan=1){
 [Windows.Controls.Grid]::SetRow($child,$row);[Windows.Controls.Grid]::SetColumn($child,$column);[Windows.Controls.Grid]::SetColumnSpan($child,$colspan);[Windows.Controls.Grid]::SetRowSpan($child,$rowspan);Add-NGChild $grid $child
}
function New-NGBorder($child,[string]$background='Surface',[int]$padding=16,[int]$radius=12){
 $b=[Windows.Controls.Border]::new();$b.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,$background);$b.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,'Border');$b.BorderThickness=[Windows.Thickness]::new(1);$b.Padding=[Windows.Thickness]::new($padding);$b.CornerRadius=[Windows.CornerRadius]::new($radius);$b.Child=$child;return $b
}
function New-NGButton($window,[string]$label,[scriptblock]$handler,[switch]$Primary){
 $b=[Windows.Controls.Button]::new();$b.Content=$label
 if($Primary){$b.Style=$window.Resources['PrimaryButton']}
 if($handler){$b.Add_Click($handler)}
 return $b
}
function New-NGScroll($child){
 $s=[Windows.Controls.ScrollViewer]::new();$s.VerticalScrollBarVisibility='Auto';$s.HorizontalScrollBarVisibility='Disabled';$s.Content=$child;return $s
}
function New-NGChoice($panel,[string]$group,[string[]]$keys,[string[]]$labels,[string]$selected){
 $buttons=@{}
 for($i=0;$i -lt $keys.Count;$i++){
  $b=[Windows.Controls.RadioButton]::new();$b.GroupName=$group;$b.Content=$labels[$i];$b.Tag=$keys[$i];$b.IsChecked=($keys[$i] -eq $selected)
  $buttons[$keys[$i]]=$b;Add-NGChild $panel $b
 }
 return $buttons
}
function Get-NGChoice($buttons){
 foreach($k in $buttons.Keys){if($buttons[$k].IsChecked){return [string]$k}}
 return ''
}
function New-NGThemeRow($window){
 $row=New-NGStack Horizontal
 $buttons=New-NGChoice $row ('theme-'+[guid]::NewGuid().ToString('N')) @('system','light','dark') @((Get-NGText ThemeSystem),(Get-NGText ThemeLight),(Get-NGText ThemeDark)) $script:NGThemePreference
 foreach($b in $buttons.Values){$b.Add_Checked({param($sender,$e)if(-not $sender.IsLoaded){return};$w=[Windows.Window]::GetWindow($sender);Set-NGUiTheme ([string]$sender.Tag) $w})}
 return [pscustomobject]@{Panel=$row;Buttons=$buttons}
}
function Set-NGUiTheme([string]$preference,$window,[switch]$NoSave){
 if($preference -notin @('system','light','dark')){return}
 $script:NGThemePreference=$preference;$script:NGThemeEffective=Resolve-NGTheme $preference
 if(-not $NoSave){try{Save-NGTheme $preference}catch{}}
 if($window){Set-NGThemeResources $window $script:NGThemeEffective}
 if($window -and $window.Tag -and (Get-NGValue $window.Tag 'ThemeButtons')){
  $buttons=$window.Tag.ThemeButtons
  if($buttons[$preference] -and -not $buttons[$preference].IsChecked){$buttons[$preference].IsChecked=$true}
 }
}
function New-NGMetric([string]$label,[string]$subtitle){
 $s=New-NGStack;$a=New-NGText $label 13 Muted $true;Add-NGChild $s $a
 $v=New-NGText '--' 26 Ink $true;$v.Margin=[Windows.Thickness]::new(0,12,0,8);Add-NGChild $s $v
 $n=New-NGText $subtitle 12 Muted;Add-NGChild $s $n
 $b=New-NGBorder $s Surface 17 13;$b.Margin=[Windows.Thickness]::new(0,0,10,10)
 return [pscustomobject]@{Panel=$b;Value=$v;Note=$n}
}
function New-NGDashboard {
 $w=New-NGWpfWindow (Get-NGText AppTitle) 1050 710
 $shell=New-NGGrid @('*') @('208','*');$w.Content=$shell
 $nav=New-NGStack;$nav.Margin=[Windows.Thickness]::new(20,24,16,16)
 $brand=New-NGText 'NetworkGuard' 22 NavInk $true;Add-NGChild $nav $brand
 $sub=New-NGText (Get-NGText Monitoring) 12 NavInk;$sub.Margin=[Windows.Thickness]::new(0,5,0,26);Add-NGChild $nav $sub
 foreach($entry in @(@('Overview','Overview'),@('Settings','Settings'),@('History','History'),@('Diagnostics','Diagnostics'),@('Updates','Updates'))){
  $btn=New-NGButton $w (Get-NGText $entry[0]) {param($sender,$e)if($sender.Tag -ne 'Overview'){Invoke-NGUiAction ([string]$sender.Tag)}}
  $btn.Tag=$entry[1];$btn.HorizontalContentAlignment='Left';$btn.Margin=[Windows.Thickness]::new(0,0,0,9)
  if($entry[1] -eq 'Overview'){$btn.Style=$w.Resources['PrimaryButton']}
  Add-NGChild $nav $btn
 }
 $ver=New-NGText "v$NGVersion" 12 NavInk;$ver.Margin=[Windows.Thickness]::new(0,20,0,3);Add-NGChild $nav $ver
 Add-NGChild $nav (New-NGText (Get-NGText LocalOnly) 11 NavInk)
 $sidebar=[Windows.Controls.Border]::new();$sidebar.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'Nav');$sidebar.Child=$nav;Add-NGCell $shell $sidebar 0 0
 $content=New-NGStack;$content.Margin=[Windows.Thickness]::new(22,19,22,18)
 $header=New-NGGrid @('Auto','Auto') @('*','Auto')
 $title=New-NGText (Get-NGText Dashboard) 28 Ink $true;Add-NGCell $header $title 0 0
 $subtitle=New-NGText (Get-NGText Subtitle) 13 Muted;$subtitle.Margin=[Windows.Thickness]::new(0,4,0,14);Add-NGCell $header $subtitle 1 0
 $theme=New-NGThemeRow $w;Add-NGCell $header $theme.Panel 0 1 1 2
 Add-NGChild $content $header
 $cards=New-NGGrid @('Auto') @('*','*','*')
 $net=New-NGMetric (Get-NGText Network) (Get-NGText CurrentState)
 $google=New-NGMetric (Get-NGText Google) (Get-NGText GoogleLatency)
 $samples=New-NGMetric (Get-NGText Session) (Get-NGText HealthRatio)
 $samples.Panel.Margin=[Windows.Thickness]::new(0,0,0,10)
 Add-NGCell $cards $net.Panel 0 0;Add-NGCell $cards $google.Panel 0 1;Add-NGCell $cards $samples.Panel 0 2
 Add-NGChild $content $cards
 $details=New-NGStack;Add-NGChild $details (New-NGText (Get-NGText Details) 18 Ink $true)
 $grid=New-NGGrid @('Auto','Auto','Auto','Auto','Auto','Auto','Auto') @('1.05*','1*','1.05*','1*')
 $grid.Margin=[Windows.Thickness]::new(0,11,0,0)
 $keys=@('Proxy','Ordinary','Dns','Gateway','ProxyPort','ClashGui','ClashCore','Service','Controller','Tun','RuntimeTun','TunTrialBlocked','Failures','Recoveries')
 $values=@{}
 for($i=0;$i -lt $keys.Count;$i++){
  $r=[int][math]::Floor($i/2);$col=2*($i%2);$k=$keys[$i]
  $caption=New-NGText (Get-NGText $k) 12 Muted;$caption.Margin=[Windows.Thickness]::new(0,7,8,7)
  $v=New-NGText (Get-NGText NotTested) 13 Ink $true;$v.Margin=[Windows.Thickness]::new(0,7,12,7);$values[$k]=$v
  Add-NGCell $grid $caption $r $col;Add-NGCell $grid $v $r ($col+1)
 }
 Add-NGChild $details $grid;Add-NGChild $content (New-NGBorder $details)
 $note=New-NGText ((Get-NGText GoogleNote)+[Environment]::NewLine+(Get-NGText SamplingNote)) 12 Muted;$note.Margin=[Windows.Thickness]::new(0,13,0,4);Add-NGChild $content $note
 Add-NGCell $shell (New-NGScroll $content) 0 1
 $w.Tag=[pscustomobject]@{Network=$net;Google=$google;Samples=$samples;Values=$values;ThemeButtons=$theme.Buttons}
 return $w
}
function Set-NGDetail($form,[string]$key,[string]$text,[string]$color='Ink'){
 $form.Tag.Values[$key].Text=$text;Set-NGForeground $form.Tag.Values[$key] $color
}
function Set-NGProbeDetail($form,[string]$key,$value){
 $color='Muted';if($null -ne $value){if($value -eq $true){$color='Good'}else{$color='Bad'}}
 Set-NGDetail $form $key (Get-NGProbeLabel $value) $color
}
function Format-NGTime($value){
 if(-not $value){return (Get-NGText NotTested)}
 try{return [datetimeoffset]::Parse([string]$value).ToLocalTime().ToString('MM-dd HH:mm:ss')}catch{return (Get-NGText Unknown)}
}
function Update-NGDashboard($form,$s,$c,[string]$display){
 $t=$form.Tag;$t.Network.Value.Text=Get-NGStateLabel $display
 $color='Warn';if($display -like 'HEALTHY_*'){$color='Good'};Set-NGForeground $t.Network.Value $color
 $t.Network.Note.Text=Get-NGText NoStatusHelp;$t.Google.Value.Text=Get-NGText NotTested;Set-NGForeground $t.Google.Value Muted;$t.Google.Note.Text=Get-NGText GoogleNote
 $t.Samples.Value.Text='--';$t.Samples.Note.Text=Get-NGText NotTested
 foreach($key in $t.Values.Keys){Set-NGDetail $form $key (Get-NGText NotTested) Muted}
 if($display -eq 'STALE'){$t.Network.Note.Text=Get-NGText StaleHelp;return}
 if(-not $s -or $display -in @('NO_STATUS','UNKNOWN')){return}
 $t.Network.Note.Text=(Get-NGModeLabel (Get-NGValue $s Mode))+' | '+(Format-NGTime (Get-NGValue $s Time))
 $g=Get-NGValue $s GoogleProbe
 if($g){
  $ok=Get-NGValue $g Success
  $t.Google.Value.Text=Get-NGProbeLabel $ok
  if($ok){$t.Google.Value.Text+=' · '+$g.ElapsedMs+' ms';Set-NGForeground $t.Google.Value Good}else{Set-NGForeground $t.Google.Value Warn}
  $route=Get-NGText OrdinaryRoute;if($g.Route -eq 'Proxy'){$route=Get-NGText ProxyRoute}
  $extra='HTTP '+$g.HttpCode;if(-not $ok){$extra=Get-NGText ('Failure_'+$g.Failure)}
  $t.Google.Note.Text=$route+' | '+$extra+' | '+(Format-NGTime $g.CheckedAt)
 }elseif($c -and -not $c.EnableGoogleCheck){$t.Google.Value.Text=Get-NGText Off}
 $m=Get-NGValue $s SessionMetrics
 if($m){$t.Samples.Value.Text=([string]$m.HealthySamplePercent)+'%';Set-NGForeground $t.Samples.Value Accent;$t.Samples.Note.Text=(Get-NGText SampleNote) -f $m.HealthySamples,$m.Samples}
 foreach($pair in @(@('Proxy','ProxyHttps'),@('Ordinary','DirectRouteHttps'),@('Dns','Dns'),@('Gateway','GatewayPing'))){Set-NGProbeDetail $form $pair[0] (Get-NGValue $s $pair[1])}
 $port=Get-NGValue $s LocalProxyPort
 if($null -ne $port){$co='Bad';if($port){$co='Good'};Set-NGDetail $form ProxyPort (([string](Get-NGValue $s ProxyPort))+' | '+(Get-NGProbeLabel $port)) $co}
 $cl=Get-NGValue $s Clash;$api=Get-NGValue $s Controller
 foreach($pair in @(@('ClashGui','GuiRunning'),@('ClashCore','CoreRunning'))){
  $v=Get-NGValue $cl $pair[1];if($null -ne $v){$k='Stopped';$co='Warn';if($v){$k='Running';$co='Good'};Set-NGDetail $form $pair[0] (Get-NGText $k) $co}
 }
 if($cl){Set-NGDetail $form Service (Get-NGText ([string]$cl.ServiceStatus))}
 if($api){Set-NGDetail $form Controller (Get-NGText ([string]$api.State)) Muted}
 Set-NGDetail $form Tun (Get-NGEnabledLabel (Get-NGValue $s TunConfigured))
 Set-NGDetail $form RuntimeTun (Get-NGEnabledLabel (Get-NGValue $api TunEnabled))
 Set-NGDetail $form TunTrialBlocked (Get-NGEnabledLabel (Get-NGValue $s TunTrialBlocked))
 Set-NGDetail $form Failures ([string](Get-NGValue $s ConsecutiveFailures '--'))
 Set-NGDetail $form Recoveries ([string](Get-NGValue $m RecoveryAttempts '--'))
}
function New-NGSettingsTab($tabs,[string]$key){
 $tab=[Windows.Controls.TabItem]::new();$tab.Header=Get-NGText $key;$p=New-NGStack;$p.Margin=[Windows.Thickness]::new(5)
 $tab.Content=New-NGScroll $p;[void]$tabs.Items.Add($tab);return $p
}
function Add-NGSettingHeading($p,[string]$key,[string]$color='Accent'){
 $t=New-NGText (Get-NGText $key) 16 $color $true;$t.Margin=[Windows.Thickness]::new(0,8,0,12);Add-NGChild $p $t
}
function Add-NGSettingField($p,[string]$key,$control){
 $g=New-NGGrid @('Auto') @('1.1*','1.4*');$g.Margin=[Windows.Thickness]::new(0,3,0,7)
 $label=New-NGText (Get-NGText $key) 13 Muted;$label.Margin=[Windows.Thickness]::new(0,0,10,0);Add-NGCell $g $label 0 0;Add-NGCell $g $control 0 1;Add-NGChild $p $g
}
function Add-NGSettingCheck($p,[string]$key,$c,$checks,[switch]$Risk){
 $b=[Windows.Controls.CheckBox]::new();$label=New-NGText (Get-NGText $key) 13 Ink
 if($Risk){Set-NGForeground $label Warn}
 $b.Content=$label;$b.IsChecked=[bool]$c.$key;$checks[$key]=$b;Add-NGChild $p $b
}
function Add-NGSettingNumber($p,[string]$key,$c,$numbers,[int]$min,[int]$max){
 $g=New-NGGrid @('Auto') @('100','*')
 $b=[Windows.Controls.TextBox]::new();$b.Text=[string]$c.$key;$b.MaxLength=6
 Add-NGCell $g $b 0 0
 $hint=New-NGText "$min – $max" 11 Muted;$hint.Margin=[Windows.Thickness]::new(8,0,0,0);Add-NGCell $g $hint 0 1
 $numbers[$key]=[pscustomobject]@{Box=$b;Min=$min;Max=$max};Add-NGSettingField $p $key $g
}
function New-NGSettings($c,[switch]$Test){
 $w=New-NGWpfWindow ((Get-NGText SettingsTitle)+' | NetworkGuard') 880 710
 $main=New-NGGrid @('Auto','*','Auto') @('*');$main.Margin=[Windows.Thickness]::new(22);$w.Content=$main
 $head=New-NGStack;Add-NGChild $head (New-NGText (Get-NGText SettingsTitle) 27 Ink $true)
 $intro=New-NGText (Get-NGText SettingsIntro) 13 Muted;$intro.Margin=[Windows.Thickness]::new(0,6,0,13);Add-NGChild $head $intro;Add-NGCell $main $head 0 0
 $tabs=[Windows.Controls.TabControl]::new();$general=New-NGSettingsTab $tabs GeneralTab;$recovery=New-NGSettingsTab $tabs RecoveryTab;$history=New-NGSettingsTab $tabs HistoryTab
 $checks=@{};$numbers=@{}
 Add-NGSettingHeading $general GeneralSection
 $modePanel=New-NGStack Horizontal;$mode=New-NGChoice $modePanel 'mode' @('Monitor','SafeAuto') @((Get-NGModeLabel Monitor),(Get-NGModeLabel SafeAuto)) $c.Mode;Add-NGSettingField $general Mode $modePanel
 $langPanel=New-NGStack Horizontal;$lang=New-NGChoice $langPanel 'language' @('auto','zh-CN','en-US') @((Get-NGText LanguageAuto),(Get-NGText LanguageChinese),(Get-NGText LanguageEnglish)) $c.Language;Add-NGSettingField $general Language $langPanel
 $theme=New-NGThemeRow $w;Add-NGSettingField $general Theme $theme.Panel
 $tip=New-NGText (Get-NGText ThemeNote) 12 Muted;$tip.Margin=[Windows.Thickness]::new(0,2,0,10);Add-NGChild $general $tip
 Add-NGSettingNumber $general IntervalSec $c $numbers 15 300
 Add-NGSettingCheck $general EnableGoogleCheck $c $checks
 Add-NGSettingNumber $general GoogleIntervalSec $c $numbers 30 3600
 Add-NGSettingCheck $general AllowDirectDiagnostics $c $checks
 Add-NGSettingHeading $recovery SafeSection
 Add-NGSettingCheck $recovery AutoFlushDns $c $checks
 Add-NGSettingCheck $recovery AllowClashServiceStart $c $checks
 Add-NGSettingNumber $recovery FailThreshold $c $numbers 3 20
 Add-NGSettingNumber $recovery CooldownSec $c $numbers 60 3600
 Add-NGSettingNumber $recovery MinDnsFlushIntervalSec $c $numbers 900 86400
 Add-NGSettingHeading $recovery RiskSection Warn;Add-NGChild $recovery (New-NGText (Get-NGText RiskHelp) 12 Warn)
 foreach($key in @('AllowClashServiceRestart','AllowDirectFallback','AllowApiDnsFlush','AllowTunRecovery')){Add-NGSettingCheck $recovery $key $c $checks -Risk}
 Add-NGSettingHeading $history HistorySection
 Add-NGSettingCheck $history EnableHistory $c $checks;Add-NGSettingNumber $history HistoryIntervalSec $c $numbers 60 3600;Add-NGSettingCheck $history EnableNotifications $c $checks
 Add-NGCell $main $tabs 1 0
 $actions=New-NGStack Horizontal;$actions.HorizontalAlignment='Right';$actions.Margin=[Windows.Thickness]::new(0,13,0,0)
 $cancel=New-NGButton $w (Get-NGText Cancel) {param($sender,$e)[Windows.Window]::GetWindow($sender).Close()};$cancel.IsCancel=$true
 $save=New-NGButton $w (Get-NGText Save) {param($sender,$e)Save-NGSettingsForm ([Windows.Window]::GetWindow($sender))} -Primary
 if($Test){$save.IsEnabled=$false}
 Add-NGChild $actions $cancel;Add-NGChild $actions $save;Add-NGCell $main $actions 2 0
 $hash='';if(-not $Test -and (Test-Path -LiteralPath $configPath)){$hash=(Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash}
 $w.Tag=[pscustomobject]@{Config=$c;Mode=$mode;Language=$lang;Checks=$checks;Numbers=$numbers;Save=$save;Hash=$hash;Tabs=$tabs;ThemeButtons=$theme.Buttons}
 return $w
}
function Get-NGSettingsValues($ctx){
 $next=$ctx.Config|ConvertTo-Json -Depth 8|ConvertFrom-Json
 $next.Mode=Get-NGChoice $ctx.Mode;$next.Language=Get-NGChoice $ctx.Language
 if(-not $next.Mode -or -not $next.Language){throw (Get-NGText ConfigInvalid)}
 foreach($k in $ctx.Checks.Keys){$next.$k=[bool]$ctx.Checks[$k].IsChecked}
 foreach($k in $ctx.Numbers.Keys){
  $entry=$ctx.Numbers[$k];$n=0
  if(-not [int]::TryParse($entry.Box.Text,[ref]$n) -or $n -lt $entry.Min -or $n -gt $entry.Max){throw (Get-NGText InvalidNumber)}
  $next.$k=$n
 }
 return $next
}
function New-NGToolForm([string]$kind){
 $title=Get-NGText Diagnostics;if($kind -eq 'Updates'){$title=Get-NGText Updates}
 $w=New-NGWpfWindow ($title+' | NetworkGuard') 930 620
 $main=New-NGGrid @('Auto','Auto','*','Auto','Auto') @('*');$main.Margin=[Windows.Thickness]::new(22);$w.Content=$main
 $head=New-NGStack;Add-NGChild $head (New-NGText $title 26 Ink $true)
 $desc=Get-NGText ReadOnly;if($kind -eq 'Updates'){$desc=Get-NGText UpdateNote}
 $sub=New-NGText $desc 12 Muted;$sub.Margin=[Windows.Thickness]::new(0,5,0,12);Add-NGChild $head $sub;Add-NGCell $main $head 0 0
 $summary=New-NGText (Get-NGText Checking) 15 Accent $true;$summary.Margin=[Windows.Thickness]::new(0,0,0,10);Add-NGCell $main $summary 1 0
 $fields=@('Target','Route','Result','Http','Latency','Reason');$widths=@('1.5*','1.1*','1*','.7*','.8*','1.3*')
 if($kind -eq 'Updates'){$fields=@('Target','Result');$widths=@('1*','2*')}
 $table=New-NGStack;$table.Tag=0
 $hdr=New-NGGrid @('Auto') $widths
 for($i=0;$i -lt $fields.Count;$i++){$x=New-NGText (Get-NGText $fields[$i]) 12 Muted $true;$x.Margin=[Windows.Thickness]::new(4,8,4,8);Add-NGCell $hdr $x 0 $i}
 Add-NGChild $table (New-NGBorder $hdr Surface2 2 8)
 $list=New-NGStack;Add-NGChild $table $list
 Add-NGCell $main (New-NGBorder (New-NGScroll $table) Surface 10 12) 2 0
 $note=Get-NGText PrivacyNote;if($kind -eq 'Updates'){$note=Get-NGText UpdateNote}
 $n=New-NGText $note 12 Muted;$n.Margin=[Windows.Thickness]::new(0,9,0,9);Add-NGCell $main $n 3 0
 $actions=New-NGStack Horizontal;$actions.HorizontalAlignment='Right'
 $open=New-NGButton $w (Get-NGText UpdateOpen) {param($sender,$e)$url=[Windows.Window]::GetWindow($sender).Tag.ReleaseUrl;if($url -match '^https://github\.com/haohaomin/NetworkGuard/releases/tag/v[0-9]+(?:\.[0-9]+){2}(?:-rc\.[0-9]+)?$'){Start-Process $url}} -Primary
 $open.IsEnabled=$false;if($kind -ne 'Updates'){$open.Visibility='Collapsed'}
 $copy=New-NGButton $w (Get-NGText CopyJson) {param($sender,$e)$raw=[Windows.Window]::GetWindow($sender).Tag.Raw;if($raw){[Windows.Clipboard]::SetText($raw)}};$copy.IsEnabled=$false
 $close=New-NGButton $w (Get-NGText Close) {param($sender,$e)[Windows.Window]::GetWindow($sender).Close()}
 foreach($b in @($open,$copy,$close)){Add-NGChild $actions $b};Add-NGCell $main $actions 4 0
 $w.Tag=[pscustomobject]@{Kind=$kind;Summary=$summary;Rows=$list;Widths=$widths;Note=$n;Copy=$copy;Open=$open;Raw='';ReleaseUrl='';Process=$null;Timer=$null;OutTask=$null;ErrTask=$null;RowCount=0}
 return $w
}
function Add-NGToolRow($ctx,[string[]]$values,[string]$resultColor='Ink'){
 $g=New-NGGrid @('Auto') $ctx.Widths
 for($i=0;$i -lt $values.Count;$i++){
  $co='Ink';if($ctx.Kind -ne 'Updates' -and $i -eq 2){$co=$resultColor}
  $t=New-NGText $values[$i] 12 $co;$t.Margin=[Windows.Thickness]::new(4,9,4,9);Add-NGCell $g $t 0 $i
 }
 if($ctx.RowCount%2 -eq 1){$g.SetResourceReference([Windows.Controls.Panel]::BackgroundProperty,'Surface2')}
 Add-NGChild $ctx.Rows $g;$ctx.RowCount++
}
function Set-NGToolResult($form,$result,[string]$raw){
 $ctx=$form.Tag;$ctx.Raw=$raw;$ctx.Copy.IsEnabled=$true;$ctx.Rows.Children.Clear();$ctx.RowCount=0
 if($ctx.Kind -eq 'Updates'){
  $status=Get-NGText UpdateNoNew;if($result.UpdateAvailable){$status=Get-NGText UpdateAvailable};$ctx.Summary.Text=$status
  Add-NGToolRow $ctx @((Get-NGText UpdateCurrent),[string]$result.InstalledVersion)
  Add-NGToolRow $ctx @((Get-NGText UpdateLatest),[string]$result.LatestCompatibleTag)
  Add-NGToolRow $ctx @((Get-NGText Preview),(Get-NGEnabledLabel $result.Preview))
  Add-NGToolRow $ctx @((Get-NGText Package),(Get-NGProbeLabel $result.PackageAvailable))
  $ctx.ReleaseUrl=[string]$result.ReleaseUrl;$ctx.Open.IsEnabled=($ctx.ReleaseUrl -match '^https://github\.com/haohaomin/NetworkGuard/releases/tag/v[0-9]+(?:\.[0-9]+){2}(?:-rc\.[0-9]+)?$')
 }else{
  $ctx.Summary.Text=(Get-NGStateLabel $result.Health.State)+' | '+(Get-NGText Gateway)+': '+(Get-NGProbeLabel $result.GatewayPing)+' | '+(Get-NGText Controller)+': '+(Get-NGText ([string]$result.Controller.State))
  foreach($p in @($result.ProxyProbes)+@($result.OrdinaryRouteProbes)){
   if(-not $p){continue};$route=Get-NGText OrdinaryRoute;if($p.Route -eq 'Proxy'){$route=Get-NGText ProxyRoute}
   $name=([uri]$p.Target).DnsSafeHost;if($name -eq 'www.google.com'){$name='Google (204)'}
   $co='Bad';if($p.Success){$co='Good'}
   Add-NGToolRow $ctx @($name,$route,(Get-NGProbeLabel $p.Success),[string]$p.HttpCode,[string]$p.ElapsedMs,(Get-NGText ('Failure_'+$p.Failure))) $co
  }
  foreach($p in @($result.DnsProbes)){if($p){$co='Bad';if($p.Success){$co='Good'};Add-NGToolRow $ctx @([string]$p.Name,(Get-NGText Dns),(Get-NGProbeLabel $p.Success),'--','--','--') $co}}
  if($ctx.RowCount -eq 0){$ctx.Note.Text=(Get-NGText NotTested)+' | '+(Get-NGText PrivacyNote)}
 }
}
function Export-NGPreview($window,[string]$path){
 $window.Show();$window.UpdateLayout()
 $visual=$window.Content;$visual.UpdateLayout()
 $width=[int][math]::Ceiling($visual.ActualWidth);$height=[int][math]::Ceiling($visual.ActualHeight)
 if($width -le 0 -or $height -le 0){throw 'Preview layout unavailable'}
 $bitmap=[Windows.Media.Imaging.RenderTargetBitmap]::new($width,$height,96,96,[Windows.Media.PixelFormats]::Pbgra32)
 $bitmap.Render($visual)
 $encoder=[Windows.Media.Imaging.PngBitmapEncoder]::new();$encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
 $stream=[IO.File]::Open($path,[IO.FileMode]::Create);try{$encoder.Save($stream)}finally{$stream.Dispose();$window.Hide()}
}
