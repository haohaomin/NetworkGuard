$NGVersion='1.0.0-rc.2'
function Get-NGInstallRoot {
 $default=Join-Path $env:ProgramFiles 'NetworkGuard'
 $key='HKLM:\SOFTWARE\NetworkGuard'
 if (-not (Test-Path -LiteralPath $key)) {return $default}
 $props=Get-ItemProperty -LiteralPath $key -ErrorAction Stop
 $property=$props.PSObject.Properties['InstallRoot']
 if (-not $property) {return $default}
 $path=[string]$property.Value
 $base=[Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine,[Microsoft.Win32.RegistryView]::Registry64)
 try {
  $reg=$base.OpenSubKey('SOFTWARE\NetworkGuard')
  if (-not $reg) {throw 'Registered runtime key is missing'}
  try {
   $registryAcl=$reg.GetAccessControl()
   if ([string]$reg.GetValue('InstallRoot') -cne $path) {throw 'Registered runtime registry value changed'}
  } finally {$reg.Close()}
 } finally {$base.Close()}
 if (-not $registryAcl.AreAccessRulesProtected -or $registryAcl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin @('S-1-5-18','S-1-5-32-544')) {throw 'Unsafe registered runtime registry ownership'}
 $registryMask=[int][Security.AccessControl.RegistryRights]::ReadKey
 foreach ($rule in $registryAcl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
  if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin @('S-1-5-18','S-1-5-32-544') -and (([int]$rule.RegistryRights -band (-bnot $registryMask)) -ne 0)) {throw 'Unsafe registered runtime registry write access'}
 }
 # A custom elevated runtime must be a protected top-level local directory.
 if ($path -notmatch '^[A-Za-z]:\\NetworkGuardRuntime$') {throw 'Invalid registered NetworkGuard runtime path'}
 $item=Get-Item -LiteralPath $path -Force -ErrorAction Stop
 if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unsafe registered runtime directory'}
 $acl=Get-Acl -LiteralPath $path
 $adminSids=@('S-1-5-18','S-1-5-32-544')
 if (-not $acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $adminSids) {throw 'Registered runtime must have protected administrator ownership'}
 $readMask=[int]([Security.AccessControl.FileSystemRights]::ReadAndExecute -bor [Security.AccessControl.FileSystemRights]::Synchronize)
 foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
  if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $adminSids -and (([int]$rule.FileSystemRights -band (-bnot $readMask)) -ne 0)) {throw 'Registered runtime permits non-administrator writes'}
 }
 $driveRoot=[IO.Path]::GetPathRoot($path)
 $parentAcl=Get-Acl -LiteralPath $driveRoot
 $parentMask=[int]([Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor [Security.AccessControl.FileSystemRights]::ChangePermissions -bor [Security.AccessControl.FileSystemRights]::TakeOwnership)
 foreach ($rule in $parentAcl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
  if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $adminSids -and -not ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -and (([int]$rule.FileSystemRights -band $parentMask) -ne 0)) {throw 'Runtime parent permits unsafe replacement'}
 }
 return $item.FullName
}
function Test-NGConfig($c) {
 if (-not $c -or $c.Mode -notin @('Monitor','SafeAuto')) {throw 'Invalid Mode'}
 if ($c.Language -cnotin @('auto','zh-CN','en-US')) {throw 'Invalid Language'}
 $bounds=@{IntervalSec=@(15,300);FailThreshold=@(3,20);CooldownSec=@(60,3600);MinDnsFlushIntervalSec=@(900,86400);HistoryIntervalSec=@(60,3600);GoogleIntervalSec=@(30,3600)}
 foreach ($name in $bounds.Keys) {
  $p=$c.PSObject.Properties[$name]
  if (-not $p -or ($p.Value -isnot [int] -and $p.Value -isnot [long]) -or $p.Value -lt $bounds[$name][0] -or $p.Value -gt $bounds[$name][1]) {throw "Invalid $name"}
 }
 foreach ($name in @('AutoFlushDns','AllowDirectDiagnostics','AllowDirectFallback','AllowClashServiceStart','AllowClashServiceRestart','AllowApiDnsFlush','AllowTunRecovery','EnableHistory','EnableNotifications','EnableGoogleCheck')) {
  $p=$c.PSObject.Properties[$name]
  if (-not $p -or $p.Value -isnot [bool]) {throw "Invalid $name"}
 }
 $allowed=@('https://www.microsoft.com/','https://www.baidu.com/','https://example.com/')
 $targets=@($c.Targets)
 if ($targets.Count -lt 2 -or $targets.Count -gt 3 -or @($targets | Select-Object -Unique).Count -ne $targets.Count) {throw 'Invalid probe targets'}
 foreach ($t in $targets) {if ($t -cnotin $allowed) {throw 'Unsupported probe URL'}}
 if ($c.AllowDirectFallback -and -not $c.AllowDirectDiagnostics) {throw 'Direct fallback requires direct diagnostics'}
 if ($c.AllowTunRecovery -and -not $c.AllowDirectDiagnostics) {throw 'TUN recovery requires direct diagnostics'}
 return $true
}
function Merge-NGConfig($template,$prior) {
 if (-not $prior) {return $template}
 $oldDefault=@('https://www.microsoft.com/','https://www.baidu.com/','https://example.com/')
 $wasOldDefault=(@($prior.Targets).Count -eq 3 -and @($oldDefault|Where-Object {$_ -cnotin @($prior.Targets)}).Count -eq 0)
 foreach ($p in $template.PSObject.Properties) {
  if ($p.Name -eq 'Targets' -and $wasOldDefault) {continue}
  if ($null -ne $prior.PSObject.Properties[$p.Name]) {$p.Value=$prior.PSObject.Properties[$p.Name].Value}
 }
 return $template
}
function Read-NGJson([string]$path) {
 if (Test-Path -LiteralPath $path -PathType Leaf) {return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json)}
 return $null
}
function Write-NGJson([string]$path,$value) {
 $tmp="$path.tmp"
 if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path).Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unsafe destination'}
 if (Test-Path -LiteralPath $tmp) {
  if ((Get-Item -LiteralPath $tmp).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe temporary file'}
  Remove-Item -LiteralPath $tmp -Force
 }
 $value | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $path -Force
}
