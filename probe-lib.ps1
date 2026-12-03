# HTTPS probes: certificate validation stays enabled. Google is an independent 204 check.
$script:NGGoogleCache=$null
function Get-NGGoogleUrl {return 'https://www.google.com/generate_204'}
function Get-NGProbeResult([string]$url,[int]$exit,[string]$code,[long]$elapsed,[int]$port=0) {
 $ok=($exit -eq 0 -and (($url -eq (Get-NGGoogleUrl) -and $code -eq '204') -or ($url -ne (Get-NGGoogleUrl) -and $code -match '^2[0-9]{2}$')))
 $failure='None'
 if(-not $ok){
  $failure=switch($exit){0 {'HttpStatus'} 5 {'Dns'} 6 {'Dns'} 7 {'Connection'} 28 {'Timeout'} 35 {'Tls'} 51 {'Tls'} 60 {'Tls'} 77 {'Tls'} default {'Other'}}
 }
 $route='Ordinary';if($port -gt 0){$route='Proxy'}
 $status='Fail';if($ok){$status='Pass'}
 [pscustomobject]@{Target=$url;Route=$route;Port=$port;HttpCode=$code;CurlExit=$exit;ElapsedMs=$elapsed;Success=$ok;Status=$status;Failure=$failure;CheckedAt=[datetime]::UtcNow.ToString('o')}
}
function Invoke-NGProbe([string]$url,[int]$port=0) {
 $allowed=@((Get-NGGoogleUrl),'https://www.baidu.com/','https://example.com/','https://www.microsoft.com/')
 if($url -cnotin $allowed -or $port -lt 0 -or $port -gt 65535){throw 'Unsupported HTTPS probe'}
 $a=@('--disable','--silent','--connect-timeout','3','--max-time','5','--output','NUL','--write-out','%{http_code}')
 if($port -gt 0){$a+=@('--proxy',"http://127.0.0.1:$port",'--noproxy','never-match.invalid')}else{$a+=@('--noproxy','*')}
 $a+=$url;$sw=[Diagnostics.Stopwatch]::StartNew();$code='000';$exit=1
 try {$code=[string](& "$env:SystemRoot\System32\curl.exe" @a);$exit=$LASTEXITCODE} catch {} finally {$sw.Stop()}
 return (Get-NGProbeResult $url $exit $code $sw.ElapsedMilliseconds $port)
}
function Get-NGGoogleObservation([int]$port,[int]$interval,[bool]$force=$false) {
 $cached=$script:NGGoogleCache
 if(-not $force -and $cached -and $cached.Port -eq $port){
  try{$age=([datetime]::UtcNow-[datetimeoffset]::Parse($cached.CheckedAt).UtcDateTime).TotalSeconds;if($age -ge 0 -and $age -lt $interval){return $cached}}catch{}
 }
 $script:NGGoogleCache=Invoke-NGProbe (Get-NGGoogleUrl) $port
 return $script:NGGoogleCache
}
function ConvertTo-NGProbeStatus($value) {
 if($null -eq $value){return 'NotTested'}
 if($value -eq $true){return 'Pass'}
 return 'Fail'
}
