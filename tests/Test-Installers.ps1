[CmdletBinding()]
param([string]$OutputDirectory)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'settings-lib.ps1')
if(-not $OutputDirectory){$OutputDirectory=Join-Path $root 'dist'}
$exe=Join-Path $OutputDirectory "NetworkGuard-v$NGVersion-Setup.exe"
$msi=Join-Path $OutputDirectory "NetworkGuard-v$NGVersion-Launcher.msi"
foreach($p in @($exe,$msi)){
 if(-not (Test-Path -LiteralPath $p) -or -not (Test-Path -LiteralPath "$p.sha256")){throw "Missing artifact $p"}
 $hash=(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
 $sum=(Get-Content -LiteralPath "$p.sha256" -Raw).Trim()
 if($sum -ine "$hash  $([IO.Path]::GetFileName($p))"){throw "Hash mismatch $p"}
}
$v=Start-Process -FilePath $exe -ArgumentList '--verify' -Wait -PassThru
if($v.ExitCode -ne 0){throw 'EXE embedded payload verification failed'}
'PASS: EXE embedded payload and published checksum'
$installer=New-Object -ComObject WindowsInstaller.Installer
$db=$installer.OpenDatabase($msi,0)
$view=$db.OpenView("SELECT Value FROM Property WHERE Property='ProductName'")
$view.Execute();$row=$view.Fetch()
if($row.StringData(1) -ne 'NetworkGuard Setup Launcher'){throw 'Unexpected MSI product'}
$view.Close()
$view=$db.OpenView('SELECT FileName FROM File')
$view.Execute();$row=$view.Fetch()
if(-not $row -or $row.StringData(1) -notmatch 'NetworkGuard-Setup\.exe$' -or $view.Fetch()){throw 'Unexpected MSI payload'}
$view.Close()
# No custom actions: MSI is staging only and never registers the user tasks as SYSTEM.
$view=$db.OpenView("SELECT Name FROM _Tables WHERE Name='CustomAction'");$view.Execute()
if($view.Fetch()){throw 'MSI contains unexpected custom actions'}
$view.Close()
[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($db)
[void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($installer)
$stage=Join-Path $OutputDirectory ('msi-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage|Out-Null
try{
 $log=Join-Path $stage 'extract.log';$target=Join-Path $stage 'payload'
 $args='/a "'+$msi+'" /qn TARGETDIR="'+$target+'" /L*v "'+$log+'"'
 $proc=Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" -ArgumentList $args -Wait -PassThru
 if($proc.ExitCode -ne 0){throw "MSI administrative extraction failed ($($proc.ExitCode))"}
 $extracted=@(Get-ChildItem -LiteralPath $target -Filter 'NetworkGuard-Setup.exe' -Recurse -File)
 if($extracted.Count -ne 1 -or (Get-FileHash -LiteralPath $extracted[0].FullName).Hash -ne (Get-FileHash -LiteralPath $exe).Hash){throw 'MSI embedded launcher mismatch'}
 'PASS: MSI database, no custom actions, administrative extraction and exact EXE hash'
}finally{Remove-Item -LiteralPath $stage -Recurse -Force}
