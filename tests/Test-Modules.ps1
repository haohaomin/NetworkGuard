$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'controller.ps1')
. (Join-Path $root 'settings-lib.ps1')
. (Join-Path $root 'history-lib.ps1')
function Assert($condition,[string]$message) {if (-not $condition) {throw $message}}
function Assert-Throws([scriptblock]$action,[string]$message) {
 $caught=$false;try {& $action | Out-Null} catch {$caught=$true};Assert $caught $message
}
$cases=@(
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'READY',$true,$true,$true,$true,$false,$false,$true),
 @('DNS_SUSPECTED',$true,'READY',$true,$true,$true,$true,$false,$false,$true),
 @('HEALTHY_PROXY',$true,'READY',$true,$true,$true,$true,$false,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$false,'READY',$true,$true,$true,$true,$false,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'LINK_NO_ROUTE',$true,$true,$true,$true,$false,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'READY',$false,$true,$true,$true,$false,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'READY',$true,$false,$true,$true,$false,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'READY',$true,$true,$false,$true,$false,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'READY',$true,$true,$true,$false,$false,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'READY',$true,$true,$true,$true,$true,$false,$false),
 @('UPSTREAM_OR_ROUTE_FAULT',$true,'READY',$true,$true,$true,$true,$false,$true,$false)
)
foreach ($c in $cases) {Assert ((Test-NGTunPolicy $c[0] $c[1] $c[2] $c[3] $c[4] $c[5] $c[6] $c[7] $c[8]) -eq $c[9]) 'TUN policy gate failed'}
'PASS: 11 TUN policy gates'
$read={return $script:fakeTun};$disable={$script:fakeTun=$false;return $true};$enable={$script:fakeTun=$true;return $true};$same={$true}
$script:fakeTun=$true
Assert ((Invoke-NGTunTrial $read $disable $enable {$true} $same) -eq 'RecoveredTunOff' -and -not $script:fakeTun) 'Successful trial failed'
$script:fakeTun=$true
Assert ((Invoke-NGTunTrial $read $disable $enable {$false} $same) -eq 'RolledBack' -and $script:fakeTun) 'Rollback failed'
$script:fakeTun=$true
Assert ((Invoke-NGTunTrial $read {throw 'simulated refusal'} $enable {$true} $same) -eq 'NotChanged' -and $script:fakeTun) 'Rejected mutation failed'
$script:fakeTun=$true
Assert ((Invoke-NGTunTrial $read {$script:fakeTun=$false;throw 'simulated timeout'} $enable {$false} $same) -eq 'RolledBack' -and $script:fakeTun) 'Timeout rollback failed'
$script:fakeTun=$true
Assert ((Invoke-NGTunTrial $read $disable {throw 'simulated rollback failure'} {$false} $same) -eq 'Uncertain') 'Uncertain rollback failed'
$script:fakeTun=$true
Assert ((Invoke-NGTunTrial $read $disable $enable {$true} {$false}) -eq 'Skipped' -and $script:fakeTun) 'Changed identity should skip'
$script:fakeTun=$true;$script:identitySame=$true
Assert ((Invoke-NGTunTrial $read {$script:fakeTun=$false;$script:identitySame=$false} $enable {$false} {$script:identitySame}) -eq 'Uncertain' -and -not $script:fakeTun) 'Changed identity should prevent rollback'
'PASS: 7 simulated TUN transaction outcomes'
$dir=Join-Path ([IO.Path]::GetTempPath()) ('NetworkGuard-tests-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
try {
 $yaml=Join-Path $dir 'test.yaml'
 @('external-controller: 127.0.0.1:9097','secret: "TEST_ONLY" # comment') | Set-Content $yaml -Encoding UTF8
 Assert ((Read-NGScalar $yaml 'secret') -ceq 'TEST_ONLY') 'Quoted scalar failed'
 Add-Content $yaml 'secret: another'
 Assert ($null -eq (Read-NGScalar $yaml 'secret')) 'Duplicate scalar accepted'
 'PASS: controller scalar parsing and ambiguous config rejection'
 $c=Read-NGJson (Join-Path $root 'config.example.json');Assert (Test-NGConfig $c) 'Default config invalid'
 $c.AllowTunRecovery=$true;Assert-Throws {Test-NGConfig $c} 'Unsafe TUN config accepted'
 $c.AllowTunRecovery=$false;$c.IntervalSec='15';Assert-Throws {Test-NGConfig $c} 'String interval accepted'
 $c.IntervalSec=15;$c.Targets=@('https://example.com/','https://example.com/');Assert-Throws {Test-NGConfig $c} 'Duplicate targets accepted'
 'PASS: 4 config validation cases'
 Write-NGHistory $dir Sample HEALTHY_PROXY
 Write-NGHistory $dir Sample PROXY_PATH_FAULT
 Write-NGHistory $dir Transition PROXY_PATH_FAULT
 Write-NGHistory $dir Recovery RECOVERY_DNS
 Write-NGHistory $dir Recovery 'bad<code>'
 Add-Content (Join-Path $dir 'history.ndjson') 'invalid record'
 $rows=@(Read-NGHistory $dir 30);$summary=Get-NGHistorySummary $rows
 Assert ($rows.Count -eq 4 -and $summary.SampleCount -eq 2 -and $summary.HealthySamplePercent -eq 50 -and $summary.Transitions -eq 1 -and $summary.RecoveryEvents -eq 1) 'History aggregate failed'
 $report=Join-Path $dir 'test.html';[void](Export-NGHistoryReport $dir $report 30)
 Assert ((Test-Path $report) -and (Get-Content $report -Raw) -match '50%' -and (Get-Content $report -Raw) -match 'RECOVERY_DNS') 'HTML report failed'
 Assert ($null -eq (Get-NGHistorySummary @()).HealthySamplePercent) 'Empty history ratio failed'
 'PASS: history aggregation, corrupt row tolerance, invalid code rejection, empty state and HTML report'
} finally {Remove-Item -LiteralPath $dir -Recurse -Force}
# A test-only local TCP server validates the actual HTTP transport. The production
# identity check is replaced ONLY within this standalone test script scope.
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Collections.Generic;
public sealed class NGMockHttp : IDisposable {
  private TcpListener listener;
  private Thread worker;
  private volatile bool stop;
  private readonly List<string> seen = new List<string>();
  public int Port { get { return ((IPEndPoint)listener.LocalEndpoint).Port; } }
  public NGMockHttp() {
    listener = new TcpListener(IPAddress.Loopback,0); listener.Start();
    worker = new Thread(Serve); worker.IsBackground=true; worker.Start();
  }
  public string[] Requests { get { lock(seen) { return seen.ToArray(); } } }
  private void Serve() {
    bool tun=true;
    while(!stop) {
      try {
        using(TcpClient client=listener.AcceptTcpClient()) {
          client.ReceiveTimeout=4000;client.SendTimeout=4000;
          using(NetworkStream stream=client.GetStream()) {
            var reader=new StreamReader(stream,Encoding.ASCII,false,1024,true);
            string req=reader.ReadLine(); if(req==null) continue;
            int len=0;string auth="";bool expect=false;string line;
            while((line=reader.ReadLine())!=null && line.Length>0) {
              if(line.StartsWith("Content-Length:",StringComparison.OrdinalIgnoreCase)) int.TryParse(line.Substring(15).Trim(),out len);
              if(line.StartsWith("Authorization:",StringComparison.OrdinalIgnoreCase)) auth=line.Substring(14).Trim();
              if(line.StartsWith("Expect:",StringComparison.OrdinalIgnoreCase) && line.IndexOf("100-continue",StringComparison.OrdinalIgnoreCase)>=0) expect=true;
            }
            if(expect){byte[] cont=Encoding.ASCII.GetBytes("HTTP/1.1 100 Continue\r\n\r\n");stream.Write(cont,0,cont.Length);stream.Flush();}
            char[] buf=new char[Math.Max(0,len)];int pos=0;while(pos<len){int n=reader.Read(buf,pos,len-pos);if(n<=0)break;pos+=n;}
            string body=new string(buf,0,pos);lock(seen){seen.Add(req+"|"+auth+"|"+body);}
            string status="204 No Content";string output="";
            if(auth!="Bearer TEST_ONLY") {status="401 Unauthorized";}
            else if(req.StartsWith("GET /configs ")) {status="200 OK";output="{\"tun\":{\"enable\":"+(tun?"true":"false")+"},\"secret\":\"NEVER_RETURN\"}";}
            else if(req.StartsWith("PATCH /configs ")) {if(body=="{\"tun\":{\"enable\":false}}")tun=false;else if(body=="{\"tun\":{\"enable\":true}}")tun=true;else status="400 Bad Request";}
            else if(!req.StartsWith("POST /cache/dns/flush "))status="404 Not Found";
            byte[] data=Encoding.UTF8.GetBytes(output);
            byte[] head=Encoding.ASCII.GetBytes("HTTP/1.1 "+status+"\r\nContent-Type: application/json\r\nContent-Length: "+data.Length+"\r\nConnection: close\r\n\r\n");
            stream.Write(head,0,head.Length);if(data.Length>0)stream.Write(data,0,data.Length);stream.Flush();
          }
        }
      } catch {if(stop)return;}
    }
  }
  public void Dispose(){stop=true;listener.Stop();worker.Join(2000);}
}
'@
$server=New-Object NGMockHttp
try {
 function Test-NGConnection($connection) {return $true}
 $connection=[pscustomobject]@{Port=$server.Port;Secret='TEST_ONLY'}
 $a=Invoke-NGApi $connection Read;Assert ($a.TunEnabled -eq $true -and $a.PSObject.Properties.Count -eq 1) 'API read/redaction failed'
 Assert (Invoke-NGApi $connection DisableTun) 'API disable request failed'
 Assert ((Invoke-NGApi $connection Read).TunEnabled -eq $false) 'API runtime verification failed'
 Assert (Invoke-NGApi $connection EnableTun) 'API enable request failed'
 Assert (Invoke-NGApi $connection FlushDns) 'API DNS flush request failed'
 Assert ((Invoke-NGApi $connection Read).TunEnabled -eq $true) 'API rollback verification failed'
 $connection.Secret='';Assert-Throws {Invoke-NGApi $connection DisableTun} 'Unauthenticated mutation accepted'
 $connection.Secret='INCORRECT';Assert-Throws {Invoke-NGApi $connection Read} '401 accepted'
 $seen=$server.Requests
 Assert ($seen.Count -eq 7 -and $seen[1] -match '^PATCH /configs HTTP/1\.1\|Bearer TEST_ONLY\|' -and $seen[4] -match '^POST /cache/dns/flush HTTP/1\.1\|Bearer TEST_ONLY\|') 'HTTP method/auth verification failed'
 'PASS: mock HTTP controller read, authenticated PATCH/POST, rollback, redaction and authorization errors'
} finally {$server.Dispose()}
