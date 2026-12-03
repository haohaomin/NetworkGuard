$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$sourceScripts=@(Get-ChildItem -LiteralPath $root -Filter *.ps1 -File)+@(Get-ChildItem -LiteralPath $PSScriptRoot -Filter *.ps1 -File)
foreach ($f in $sourceScripts) {
 $tokens=$null;$errors=$null
 [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName,[ref]$tokens,[ref]$errors)
 if ($errors) {throw ('Parse failed: '+$f.Name+': '+($errors | Out-String))}
 "PARSE PASS $($f.Name)"
}
& (Join-Path $root 'guard.ps1') -SelfTest
& (Join-Path $root 'apply-settings.ps1') -SelfTest
& (Join-Path $PSScriptRoot 'Test-Modules.ps1')
& (Join-Path $PSScriptRoot 'Test-Probes.ps1')
& (Join-Path $root 'tray.ps1') -SelfTest
& (Join-Path $root 'update.ps1') -SelfTest
$c=Get-Content (Join-Path $root 'config.example.json') -Raw | ConvertFrom-Json
if ($c.Mode -ne 'Monitor' -or $c.Language -ne 'auto' -or -not $c.EnableGoogleCheck -or 'https://www.microsoft.com/' -in $c.Targets -or $c.AllowDirectDiagnostics -or $c.AllowDirectFallback -or $c.AllowClashServiceRestart -or $c.AllowTunRecovery -or $c.AllowApiDnsFlush -or $c.FailThreshold -lt 3 -or $c.CooldownSec -lt 60) {throw 'Unsafe public defaults'}
'PASS: public config defaults'
