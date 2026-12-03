# NetworkGuard for Windows

Local Windows network watchdog and conservative self-recovery for Clash Verge Rev / Mihomo, using Windows PowerShell 5.1 and WinForms.

**1.0.0-rc.1 is a prerelease, not a stable 1.0 release.**

## Features

- Physical link/IP/route checks, DNS and multiple certificate-validated HTTPS probes, local proxy/Clash GUI/core/service diagnostics.
- Verified loopback Mihomo controller readout; optional authenticated DNS flush and gated runtime TUN disable/rollback trial.
- SafeAuto can clear Windows DNS cache and start a verified stopped Clash service. Running-service restart, direct fallback, API DNS flush and TUN trials are separate opt-ins.
- Independent non-elevated Windows tray, dashboard, state-change notifications and graphical settings (UAC required to change configuration).
- Bounded local history, UTC event timeline, HTML report and JSON summaries.
- Per-user logon tasks, action cooldowns/circuit breakers, upgrade backup, install ZIP with SHA-256, manual update check and verified download.

## Install or upgrade

Download the ZIP and its .sha256 file from [Releases](https://github.com/haohaomin/NetworkGuard/releases), verify the digest and review source, extract, and double-click setup.cmd. Alternatively, in administrator PowerShell:

```powershell
git clone https://github.com/haohaomin/NetworkGuard.git
cd NetworkGuard
.\tests\Test-NetworkGuard.ps1
.\install.ps1 -Start
```

Fresh installations default to Monitor. Use -SafeAuto only if you want bounded repairs; -NoTray omits the tray. Upgrades preserve known settings and back up the old installation files/config. Scheduled tasks execute from Program Files, not a user-writable checkout. The guard is elevated; the tray is not. Closing the tray does not stop the guard.

RemoteSigned may block downloaded unsigned scripts. After verifying the digest and reviewing source, unblock the trusted ZIP before extraction if necessary. Do not weaken global execution policy. A checksum is not a code signature.

## Operations

```powershell
& "$env:ProgramFiles\NetworkGuard\guard.ps1" -Diagnose
Get-Content "$env:ProgramFiles\NetworkGuard\status.json"
& "$env:ProgramFiles\NetworkGuard\report.ps1" -Days 30 -Open
& "$env:ProgramFiles\NetworkGuard\report.ps1" -Days 7 -Json
& "$env:ProgramFiles\NetworkGuard\update.ps1" -IncludePreview
& "$env:ProgramFiles\NetworkGuard\update.ps1" -IncludePreview -Download
Stop-ScheduledTask -TaskName NetworkGuard
Start-ScheduledTask -TaskName NetworkGuard
& "$env:ProgramFiles\NetworkGuard\uninstall.ps1"
```

Double-click the tray icon (possibly hidden in notification overflow) to open the dashboard. Right-click for settings, history report, diagnostics and update check. Edit installed config.json or save through the settings window; restart the watchdog to apply manual edits. Update checks are explicitly initiated, not background telemetry. Downloads are verified against the associated release SHA-256 and are never executed automatically.

## Safety and privacy

Controller integration uses only a verified IPv4 loopback listener in the expected Clash service core layout. Credentials remain in process memory and are excluded from diagnostics and history. NetworkGuard does not enable the controller, edit Clash YAML, or open ports. See [Mihomo API](https://wiki.metacubex.one/en/api/).

TUN trials require explicit opt-in, direct diagnostics, a functioning physical link and gateway, confirmed configured/runtime TUN, an authenticated controller and no other active nonphysical adapters. Failed trials attempt rollback only against the same verified runtime/configuration. Successful trials leave runtime TUN disabled, and successful or uncertain trials block repeats until manual review of tun-state.json and actual Clash state. Restore TUN manually if appropriate. Stop the guard and back up/remove that state file only after checking actual state and deliberately deciding whether another trial is appropriate. Direct fallback and TUN changes can expose direct application traffic. This is not a VPN kill switch. DNS server addresses, network adapters and Winsock are not reset.

History is bounded to about 8 MiB plus the final record, with minute-scale samples and transition/recovery events. The healthy sample percentage is not a time-weighted uptime SLA. History starts with the new version. Runtime files and reports stay local; review sensitive details before sharing. No telemetry.

## Test and build

```powershell
.\tests\Test-NetworkGuard.ps1
.\build-package.ps1
```

Tests cover policy, mock TUN transactions, actual HTTP against a simulated local controller, configuration validation, history, report, UI construction and updates. Real outage injection, live TUN mutation, real service restart and broad long-duration compatibility testing are still outstanding. Unsupported controller/Clash layouts are treated conservatively.

MIT License.
