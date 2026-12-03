[CmdletBinding()]
param([switch]$IncludePreview,[switch]$Download,[switch]$SelfTest)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'settings-lib.ps1')
$repo='haohaomin/NetworkGuard'
function Convert-NGVersion([string]$tag) {
 if ($tag -notmatch '^v?(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})(?:-rc\.(0|[1-9][0-9]{0,5}))?$') {return $null}
 $major=[int]$Matches[1];$minor=[int]$Matches[2];$patch=[int]$Matches[3];$rc=[int]::MaxValue
 if ($Matches.ContainsKey(4)) {$rc=[int]$Matches[4]}
 [pscustomobject]@{Major=$major;Minor=$minor;Patch=$patch;Rc=$rc}
}
function Compare-NGVersion($a,$b) {
 if (-not $a -or -not $b) {throw 'Invalid release version'}
 foreach ($key in @('Major','Minor','Patch','Rc')) {
  if ($a.$key -gt $b.$key) {return 1}
  if ($a.$key -lt $b.$key) {return -1}
 }
 return 0
}
function Find-NGRelease($releases,[bool]$preview) {
 $best=$null;$bestVersion=$null
 foreach ($r in $releases) {
  if ($r.draft -or ($r.prerelease -and -not $preview)) {continue}
  $tag=[string]$r.tag_name;$v=Convert-NGVersion $tag
  if (-not $v -or $tag -notmatch '^v' -or (-not $preview -and $v.Rc -ne [int]::MaxValue)) {continue}
  if (-not $best -or (Compare-NGVersion $v $bestVersion) -gt 0) {$best=$r;$bestVersion=$v}
 }
 return $best
}
function Test-NGChecksum([string]$line,[string]$expectedName,[string]$actual) {
 if ($line -notmatch '^([0-9a-fA-F]{64})[ ]+\*?([A-Za-z0-9._-]+)\s*$') {return $false}
 return ($Matches[2] -ceq $expectedName -and $Matches[1] -ieq $actual)
}
if ($SelfTest) {
 $a=Convert-NGVersion 'v1.0.0-rc.1';$b=Convert-NGVersion 'v1.0.0-rc.2';$c=Convert-NGVersion 'v1.0.0'
 if ((Compare-NGVersion $a $b) -ne -1 -or (Compare-NGVersion $b $c) -ne -1 -or (Compare-NGVersion $c $c) -ne 0 -or (Convert-NGVersion '../1.0.0')) {throw 'Version comparison failed'}
 $rs=@([pscustomobject]@{draft=$false;prerelease=$true;tag_name='v1.0.0-rc.2'},[pscustomobject]@{draft=$false;prerelease=$false;tag_name='v0.2.0'})
 if ((Find-NGRelease $rs $false).tag_name -ne 'v0.2.0' -or (Find-NGRelease $rs $true).tag_name -ne 'v1.0.0-rc.2') {throw 'Release selection failed'}
 $hash='a'*64
 if (-not (Test-NGChecksum "$hash  NetworkGuard-v1.0.0.zip" 'NetworkGuard-v1.0.0.zip' $hash) -or (Test-NGChecksum "$hash  wrong.zip" 'NetworkGuard-v1.0.0.zip' $hash) -or (Test-NGChecksum "$hash  NetworkGuard-v1.0.0.zip" 'NetworkGuard-v1.0.0.zip' ('b'*64))) {throw 'Checksum validation failed'}
 'PASS: version ordering, preview selection and checksum validation';return
}
# Explicit user-initiated HTTPS check only; no background auto-download or execution.
$headers=@{'User-Agent'='NetworkGuard';'Accept'='application/vnd.github+json'}
$response=Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $headers -TimeoutSec 15 -ErrorAction Stop
$release=Find-NGRelease @($response) ([bool]$IncludePreview)
if (-not $release) {throw 'No compatible release found'}
$tag=[string]$release.tag_name
$current=Convert-NGVersion $NGVersion
$available=(Compare-NGVersion (Convert-NGVersion $tag) $current) -gt 0
$releaseUrl="https://github.com/$repo/releases/tag/$tag"
$name="NetworkGuard-$tag.zip";$sumName="$name.sha256"
$assets=@($release.assets | ForEach-Object name)
$packaged=($name -cin $assets -and $sumName -cin $assets)
$result=[ordered]@{InstalledVersion=$NGVersion;LatestCompatibleTag=$tag;UpdateAvailable=$available;Preview=[bool]$release.prerelease;ReleaseUrl=$releaseUrl;PackageAvailable=$packaged;DownloadedPath=$null;SHA256=$null}
if ($Download) {
 if (-not $available) {$result.Message='No newer compatible version; nothing downloaded'}
 elseif (-not $packaged) {throw 'Release has no verified package/checksum pair'}
 else {
  $dir=Join-Path $env:LOCALAPPDATA ('NetworkGuard\Downloads\'+[guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  $zip=Join-Path $dir $name;$sum=Join-Path $dir $sumName
  try {
   $base="https://github.com/$repo/releases/download/$tag"
   Invoke-WebRequest -UseBasicParsing -Uri "$base/$sumName" -OutFile $sum -TimeoutSec 20 -Headers $headers
   if ((Get-Item -LiteralPath $sum).Length -gt 4096) {throw 'Invalid checksum file'}
   Invoke-WebRequest -UseBasicParsing -Uri "$base/$name" -OutFile $zip -TimeoutSec 60 -Headers $headers
   if ((Get-Item -LiteralPath $zip).Length -gt 50MB) {throw 'Package exceeds size limit'}
   $hash=(Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
   if (-not (Test-NGChecksum ((Get-Content -LiteralPath $sum -Raw).Trim()) $name $hash)) {throw 'SHA256 verification failed'}
   $result.DownloadedPath=$zip;$result.SHA256=$hash
   $result.Message='Checksum matched release asset. Review source and install manually; not a code signature.'
  } catch {Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue;throw}
 }
}
[pscustomobject]$result | ConvertTo-Json -Depth 5
