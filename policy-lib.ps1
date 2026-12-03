# Policy data and safe-point configuration revisions. No command execution here.
function Get-NGPolicyFields {
 return @('Mode','IntervalSec','FailThreshold','CooldownSec','MinDnsFlushIntervalSec','HistoryIntervalSec','GoogleIntervalSec','AutoFlushDns','AllowClashServiceStart','AllowClashServiceRestart','AllowDirectDiagnostics','AllowDirectFallback','AllowApiDnsFlush','AllowTunRecovery','EnableHistory','EnableGoogleCheck')
}
function Get-NGRiskFields {return @('AllowDirectFallback','AllowClashServiceRestart','AllowApiDnsFlush','AllowTunRecovery')}
function Get-NGHashBytes([byte[]]$bytes){
 $sha=[Security.Cryptography.SHA256]::Create()
 try{return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Read-NGConfigSnapshot([string]$path){
 $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
 if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $item.Length -gt 32768){throw 'Unsafe config file'}
 $bytes=[IO.File]::ReadAllBytes($item.FullName)
 if($bytes.Length -gt 32768){throw 'Oversized config'}
 $encoding=New-Object Text.UTF8Encoding($false,$true)
 $cfg=$encoding.GetString($bytes).TrimStart([char]0xFEFF)|ConvertFrom-Json
 [void](Test-NGConfig $cfg)
 return [pscustomobject]@{Config=$cfg;Hash=(Get-NGHashBytes $bytes);Bytes=$bytes}
}
function Get-NGPolicy($config){
 $result=[ordered]@{}
 foreach($key in (Get-NGPolicyFields)){$result[$key]=$config.$key}
 return [pscustomobject]$result
}
function Get-NGPolicyChanges($before,$after){
 foreach($key in (Get-NGPolicyFields)){if($before.$key -cne $after.$key){$key}}
}
function Get-NGNewRisks($before,$after){
 foreach($key in (Get-NGRiskFields)){if(-not $before.$key -and $after.$key){$key}}
}
function Merge-NGPolicy($config,$request){
 $fields=@(Get-NGPolicyFields)
 if(-not $request -or $request -isnot [pscustomobject]){throw 'Invalid policy object'}
 $keys=@($request.PSObject.Properties.Name)
 if($keys.Count -ne $fields.Count -or @($keys|Where-Object {$_ -cnotin $fields}).Count -ne 0){throw 'Unexpected policy property'}
 $next=$config|ConvertTo-Json -Depth 10|ConvertFrom-Json
 foreach($key in $fields){$next.$key=$request.$key}
 [void](Test-NGConfig $next)
 return $next
}
function Write-NGConfigBytes([string]$path,[byte[]]$bytes){
 # Same-directory atomic replacement; only called by the protected elevated writer.
 $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
 if($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $bytes.Length -gt 32768){throw 'Unsafe config replacement'}
 $dir=$item.DirectoryName
 $tmp=Join-Path $dir ('config-'+[guid]::NewGuid().ToString('N')+'.tmp')
 $bak=Join-Path $dir ('config-'+[guid]::NewGuid().ToString('N')+'.bak')
 try{
  $fs=[IO.FileStream]::new($tmp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
  try{$fs.Write($bytes,0,$bytes.Length);$fs.Flush($true)}finally{$fs.Dispose()}
  [IO.File]::Replace($tmp,$item.FullName,$bak,$false)
 }finally{
  foreach($p in @($tmp,$bak)){if(Test-Path -LiteralPath $p){Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue}}
 }
}
function New-NGPolicyBytes($config){
 return ,([Text.UTF8Encoding]::new($false).GetBytes(($config|ConvertTo-Json -Depth 10)))
}
function Get-NGPolicyMutex {
 $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
 return (New-Object Threading.Mutex($false,"Local\NetworkGuardPolicy-$sid"))
}
