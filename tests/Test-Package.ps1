$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$dir=Join-Path ([IO.Path]::GetTempPath()) ('NG-package-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
try {
 $build=& (Join-Path $root 'build-package.ps1') -OutputDirectory $dir
 if (-not (Test-Path $build.Package) -or -not (Test-Path $build.Checksum)) {throw 'Missing release assets'}
 $actual=(Get-FileHash -LiteralPath $build.Package -Algorithm SHA256).Hash
 if ($actual -ne $build.SHA256 -or (Get-Content -LiteralPath $build.Checksum -Raw) -notmatch ('^'+$actual+'  ')) {throw 'Checksum mismatch'}
 $extract=Join-Path $dir 'extract';Expand-Archive -LiteralPath $build.Package -DestinationPath $extract
 $expected=@('guard.ps1','controller.ps1','settings-lib.ps1','history-lib.ps1','localization.ps1','probe-lib.ps1','wpf-ui.ps1','workbench.ps1','policy-lib.ps1','preferences-lib.ps1','apply-settings.ps1','report.ps1','tray.ps1','update.ps1','install.ps1','uninstall.ps1','config.example.json','setup.cmd','README.md','README.en.md','LICENSE','CHANGELOG.md','SECURITY.md')
 $actualFiles=@(Get-ChildItem $extract -File -Recurse -Force)
 if ($actualFiles.Count -ne $expected.Count -or @($actualFiles | Where-Object {$_.Name -notin $expected -or $_.DirectoryName -ne $extract}).Count -gt 0) {throw 'Unexpected package content'}
 foreach ($f in $expected) {if (-not (Test-Path -LiteralPath (Join-Path $extract $f))) {throw "Missing asset $f"}}
 & (Join-Path $extract 'guard.ps1') -SelfTest
 & (Join-Path $extract 'apply-settings.ps1') -SelfTest
 & (Join-Path $extract 'tray.ps1') -SelfTest
 & (Join-Path $extract 'update.ps1') -SelfTest
 'PASS: release ZIP allowlist, SHA256 and extracted package self-tests'
} finally {Remove-Item -LiteralPath $dir -Recurse -Force}
