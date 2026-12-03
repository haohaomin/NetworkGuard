[CmdletBinding()]
param([string]$OutputDirectory,[string]$WixPath,[switch]$SkipMsi)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'settings-lib.ps1')
if(-not $OutputDirectory){$OutputDirectory=Join-Path $PSScriptRoot 'dist'}
New-Item -ItemType Directory -Path $OutputDirectory -Force|Out-Null
$OutputDirectory=(Get-Item -LiteralPath $OutputDirectory).FullName
$built=& (Join-Path $PSScriptRoot 'build-package.ps1') -OutputDirectory $OutputDirectory
if(-not $built.Package -or -not (Test-Path -LiteralPath $built.Package)){throw 'Missing ZIP payload'}
if($NGVersion -notmatch '^(\d+)\.(\d+)\.(\d+)(?:-rc\.(\d+))?$'){throw 'Unexpected release version'}
$major=[int]$Matches[1];$minor=[int]$Matches[2];$patch=[int]$Matches[3];$rc=0
if($Matches[4]){$rc=[int]$Matches[4]}
$fileVersion="$major.$minor.$patch.$rc"
# MSI orders previews below 1.0.0 and can distinguish successive RCs.
$msiVersion="$major.$minor.$patch"
if($rc -gt 0){if($major -ne 1 -or $minor -ne 0 -or $patch -ne 0 -or $rc -gt 65535){throw 'Update MSI prerelease version mapping'};$msiVersion="0.99.$rc"}
$csc=Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if(-not (Test-Path -LiteralPath $csc)){throw 'The Windows .NET Framework x64 C# compiler is required'}
$stage=Join-Path $OutputDirectory ('installer-build-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage|Out-Null
try{
 $info=Join-Path $stage 'BuildInfo.cs'
 $metadata=@"
using System.Reflection;
[assembly: AssemblyTitle("NetworkGuard Setup")]
[assembly: AssemblyDescription("Interactive NetworkGuard install and upgrade")]
[assembly: AssemblyCompany("NetworkGuard contributors")]
[assembly: AssemblyProduct("NetworkGuard")]
[assembly: AssemblyVersion("$fileVersion")]
[assembly: AssemblyFileVersion("$fileVersion")]
[assembly: AssemblyInformationalVersion("$NGVersion")]
internal static class BuildInfo {
 public const string Version = "$NGVersion";
 public const string PayloadSha256 = "$($built.SHA256)";
}
"@
 [IO.File]::WriteAllText($info,$metadata,(New-Object Text.UTF8Encoding($true)))
 $exe=Join-Path $OutputDirectory "NetworkGuard-v$NGVersion-Setup.exe"
 $source=Join-Path $PSScriptRoot 'installer\Setup.cs'
 $manifest=Join-Path $PSScriptRoot 'installer\setup.manifest'
 $arguments=@('/nologo','/target:winexe','/platform:x64','/optimize+','/codepage:65001',('/out:'+$exe),('/win32manifest:'+$manifest),('/resource:'+$built.Package+',NetworkGuard.Payload.zip'),'/reference:System.Windows.Forms.dll','/reference:System.Drawing.dll','/reference:System.IO.Compression.dll','/reference:System.IO.Compression.FileSystem.dll',$source,$info)
 & $csc @arguments
 if($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $exe)){throw 'EXE compilation failed'}
 $verify=Start-Process -FilePath $exe -ArgumentList '--verify' -PassThru -Wait
 if($verify.ExitCode -ne 0){throw 'Embedded EXE payload verification failed'}
 $hash=(Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant()
 "$hash  $([IO.Path]::GetFileName($exe))"|Set-Content -LiteralPath "$exe.sha256" -Encoding ASCII
 [pscustomobject]@{Kind='EXE';Package=$exe;Checksum="$exe.sha256";SHA256=$hash}
 if(-not $SkipMsi){
  if(-not $WixPath){$WixPath=Join-Path $PSScriptRoot 'dist\tools\wix\wix.exe'}
  if(-not (Test-Path -LiteralPath $WixPath)){throw 'WiX 5.0.2 is required. See installer/README.md or use -SkipMsi.'}
  $msi=Join-Path $OutputDirectory "NetworkGuard-v$NGVersion-Launcher.msi"
  & $WixPath build (Join-Path $PSScriptRoot 'installer\Launcher.wxs') -arch x64 -d "SetupExe=$exe" -d "MsiVersion=$msiVersion" -o $msi
  if($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $msi)){throw 'MSI build failed'}
  $hash=(Get-FileHash -LiteralPath $msi -Algorithm SHA256).Hash.ToLowerInvariant()
  "$hash  $([IO.Path]::GetFileName($msi))"|Set-Content -LiteralPath "$msi.sha256" -Encoding ASCII
  [pscustomobject]@{Kind='MSI launcher';Package=$msi;Checksum="$msi.sha256";SHA256=$hash}
 }
}finally{Remove-Item -LiteralPath $stage -Recurse -Force}
