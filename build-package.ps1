[CmdletBinding()]
param([string]$OutputDirectory)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'settings-lib.ps1')
if (-not $OutputDirectory) {$OutputDirectory=Join-Path $PSScriptRoot 'dist'}
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$OutputDirectory=(Get-Item -LiteralPath $OutputDirectory).FullName
$files=@('guard.ps1','controller.ps1','settings-lib.ps1','history-lib.ps1','localization.ps1','probe-lib.ps1','wpf-ui.ps1','workbench.ps1','policy-lib.ps1','preferences-lib.ps1','apply-settings.ps1','report.ps1','tray.ps1','update.ps1','install.ps1','uninstall.ps1','config.example.json','setup.cmd','README.md','README.en.md','LICENSE','CHANGELOG.md','SECURITY.md')
$stage=Join-Path ([IO.Path]::GetTempPath()) ('NetworkGuard-build-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
 foreach ($f in $files) {Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination $stage}
 $name="NetworkGuard-v$NGVersion.zip";$path=Join-Path $OutputDirectory $name
 Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $path -CompressionLevel Optimal -Force
 $hash=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
 "$hash  $name" | Set-Content -LiteralPath "$path.sha256" -Encoding ASCII
 [pscustomobject]@{Package=$path;Checksum="$path.sha256";SHA256=$hash;FileCount=$files.Count}
} finally {Remove-Item -LiteralPath $stage -Recurse -Force}
