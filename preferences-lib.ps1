# User-owned UI preferences. Never used by elevated recovery decisions.
function Read-NGPreference([string]$name,$default){
 if($name -notin @('Language','Theme','Notifications')){return $default}
 try{$p=Get-ItemProperty -LiteralPath 'HKCU:\Software\NetworkGuard' -Name $name -ErrorAction Stop;$v=$p.$name
  if($name -eq 'Language' -and $v -cin @('auto','zh-CN','en-US')){return [string]$v}
  if($name -eq 'Theme' -and $v -cin @('system','light','dark')){return [string]$v}
  if($name -eq 'Notifications' -and $v -in @(0,1)){return ([int]$v -eq 1)}
 }catch{}
 return $default
}
function Save-NGPreference([string]$name,$value){
 $type='String'
 switch -CaseSensitive ($name){
  Language {if($value -cnotin @('auto','zh-CN','en-US')){throw 'Invalid language'}}
  Theme {if($value -cnotin @('system','light','dark')){throw 'Invalid theme'}}
  Notifications {if($value -isnot [bool]){throw 'Invalid notification preference'};$value=[int]$value;$type='DWord'}
  default {throw 'Invalid preference'}
 }
 $key='HKCU:\Software\NetworkGuard'
 if(-not (Test-Path -LiteralPath $key)){New-Item -Path $key -Force|Out-Null}
 New-ItemProperty -LiteralPath $key -Name $name -Value $value -PropertyType $type -Force|Out-Null
}
