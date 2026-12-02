# NetworkGuard for Windows

A lightweight local network watchdog for Clash Verge Rev / Mihomo. Windows PowerShell 5.1; no extra runtime or cloud service.

Features: physical link and IP/route checks; loopback proxy TCP and TLS-verified HTTPS probes; read-only detailed diagnostics (Clash GUI/core/service, possible TUN/VPN adapters, controller listener, per-target HTTP status and latency, DNS and gateway); rotating logs, status JSON and session health samples.

SafeAuto can clear the local DNS cache and start a stopped, verified Clash service when the GUI is running, the core is absent and the expected proxy port is closed. Restarting a running service and temporary system-proxy bypass are separate, disabled-by-default opt-ins. The tool never force-stops the GUI/core, resets adapters, changes DNS servers, resets Winsock or disables TUN. Recovery has failure thresholds, cooldowns and persisted rate limits.

## Install or upgrade (administrator PowerShell)

```powershell
git clone https://github.com/haohaomin/NetworkGuard.git
cd NetworkGuard
.\tests\Test-NetworkGuard.ps1
.\guard.ps1 -Once
.\install.ps1 -Start -SafeAuto
```

Omit SafeAuto for a fresh monitor-only install. Upgrades preserve recognized settings and back up prior source/config. The elevated task runs from Program Files at user logon, not from the source clone.

## Operations

```powershell
& "$env:ProgramFiles\NetworkGuard\guard.ps1" -Diagnose
Get-Content "$env:ProgramFiles\NetworkGuard\status.json"
Get-Content "$env:ProgramFiles\NetworkGuard\guard.log" -Tail 20
Stop-ScheduledTask -TaskName NetworkGuard
Start-ScheduledTask -TaskName NetworkGuard
& "$env:ProgramFiles\NetworkGuard\uninstall.ps1"
```

-Once and -Diagnose are read-only; -SelfTest tests policy without modifying networking. Edit installed config.json as administrator and restart the task. Direct diagnostics and direct fallback default to false for new installs. Ordinary-route probes may still traverse OS TUN/VPN. Direct fallback may expose application traffic; leave it disabled unless you accept that tradeoff. No API secrets are read, and no diagnostics are automatically uploaded.

## Limits

Service recovery only supports known Clash Verge service layouts; a service start may not restart its core. TUN detection is heuristic. Session healthy samples are not an uptime SLA. No live outage injection, service restart or proxy-switching recovery has been validated on the author's active connection. This is not a VPN kill switch. PAC and unsupported proxies are treated conservatively.

MIT License. See SECURITY.md.
