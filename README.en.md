# NetworkGuard for Windows

A local Windows network watchdog and conservative recovery tool for Clash Verge Rev / Mihomo, built with Windows PowerShell 5.1 and WPF/XAML, using the native Windows notification icon.

**1.0.0-rc.4 is a prerelease, not a stable 1.0 release.**

## Features

- Physical link/IP/route checks, DNS, certificate-validated HTTPS and local proxy/Clash GUI/core/service diagnostics.
- Independent Google 204 connectivity probe with path, response code, latency, timestamp and failure classification. A Google-only failure does not trigger general recovery. Default general targets are Baidu and Example; the former Microsoft default is removed during migration, and custom target lists are preserved.
- Single-window WPF workspace with overview, settings, history, diagnostics and updates; Chinese and English catalogs. Language, theme and notifications are immediate per-user preferences and require no elevation or restart.
- Changed protected policies require one administrator approval at Apply. A fixed, validated policy helper accepts only allowlisted fields, and the guard reloads the revision at a safe check boundary without restarting.
- SafeAuto can clear Windows DNS cache or start a stopped, verified Clash service after repeated failures. Optional authenticated Mihomo DNS flush, running-service restart, direct fallback and gated runtime TUN trials are off by default.
- Bounded local history, daily sample trends, event timeline, bilingual HTML reports and JSON summaries.
- Per-user logon tasks, action cooldowns/circuit breakers, protected install path support, configuration migration and backup, standalone EXE installer, MSI deployment launcher, ZIP and SHA-256 checksums.

## Install or upgrade

Download an artifact and its SHA-256 file from [Releases](https://github.com/haohaomin/NetworkGuard/releases). Verify the digest and review the source.

- **Setup.exe (recommended):** interactive standalone install/upgrade wizard with UAC and an embedded verified ZIP.
- **Launcher.msi:** stages the setup executable and Start menu shortcut; the intended signed-in user runs NetworkGuard Setup to activate the watchdog. MSI removal removes only the launcher, not the activated watchdog.
- **ZIP:** extract and double-click setup.cmd, or use administrator PowerShell:

```powershell
git clone https://github.com/haohaomin/NetworkGuard.git
cd NetworkGuard
.\tests\Test-NetworkGuard.ps1
.\install.ps1 -Start -Language en-US
```

Fresh installations default to Monitor. Use -SafeAuto only if you want bounded recovery; -NoTray omits the tray. Language accepts auto, zh-CN or en-US. Upgrades preserve recognized settings/history and back up previous files. The elevated task runs from a protected installation directory, not a user-writable checkout; the tray runs without elevation. Closing the tray does not stop the guard.

Program Files is the default. An existing administrator-registered top-level local runtime (HKLM:\SOFTWARE\NetworkGuard, InstallRoot) is reused only after its registry and filesystem ACLs are verified.

RemoteSigned may block downloaded unsigned scripts. Verify the digest and review source, then unblock the trusted ZIP before extraction if necessary. Never weaken global execution policy. A checksum is not a code signature.

## UI and operations

Double-click the shield icon (possibly in notification overflow) to open the WPF workspace. The sidebar and tray menu select pages in the same main window. History trends and events are displayed inline, with optional HTML export. Settings has Personal, Monitoring, Recovery and History tabs. Language, light/dark/system appearance and desktop notifications persist immediately for the current user. Editing settings does not elevate. Only a changed protected policy requires UAC at Apply; newly enabled high-risk operations have an inline acknowledgement. The guard validates and reloads the revision at a safe check boundary without a process restart. The diagnostic grid lists proxy/ordinary path, status, HTTP response, latency and error type. Not tested means a check was unnecessary or disabled. Machine-readable JSON/log keys remain stable English codes.

```powershell
$ng = Join-Path $env:ProgramFiles 'NetworkGuard'
$registered = (Get-ItemProperty 'HKLM:\SOFTWARE\NetworkGuard' -ErrorAction SilentlyContinue).InstallRoot
if ($registered) { $ng = $registered }
& "$ng\guard.ps1" -Diagnose
Get-Content "$ng\status.json"
& "$ng\report.ps1" -Days 30 -Language en-US -Open
& "$ng\report.ps1" -Days 7 -Json
& "$ng\update.ps1" -IncludePreview
& "$ng\update.ps1" -IncludePreview -Download
```

Administrators can stop/start the NetworkGuard task. Run & "$ng\uninstall.ps1" to uninstall. Update checks are user-initiated, not background telemetry; downloads are verified against the release checksum and never executed automatically.

## Configuration

Edit the installed config.json or use the settings UI. The guard validates and reloads changed configurations at check boundaries; invalid configurations pause recovery. config-ack.json records the loaded revision. Personal preferences are stored separately for the current Windows user; Language and EnableNotifications in config.json are initial defaults. Default Mode=Monitor, Language=auto, IntervalSec=15, FailThreshold=3, EnableGoogleCheck=true, GoogleIntervalSec=60, CooldownSec=60, MinDnsFlushIntervalSec=900, AutoFlushDns=true, AllowClashServiceStart=true, HistoryIntervalSec=60. History and notifications are enabled. Ordinary-route diagnostics, direct fallback, running-service restart, API DNS flush and TUN recovery are opt-ins.

## Safety and privacy

Controller integration uses a verified IPv4 loopback listener in the expected Clash service core layout. Credentials remain in process memory and are excluded from outputs/history. NetworkGuard does not enable the controller, edit Clash YAML or open ports. See the [Mihomo API](https://wiki.metacubex.one/en/api/).

TUN trials require explicit opt-in, ordinary-route diagnostics, a functioning physical link and gateway, confirmed configured/runtime TUN, an authenticated controller and no other active nonphysical adapters. Failed trials attempt rollback only against the same verified runtime/configuration. Successful trials leave runtime TUN disabled; successful or uncertain trials block repeats until manual review of tun-state.json and actual Clash state. Restore TUN manually if appropriate. Stop the guard before backing up/removing the state file, and only after verifying actual state and deciding whether another trial is appropriate. Ordinary-route probes bypass HTTP proxy, not necessarily OS TUN/VPN. Direct fallback and TUN changes can expose direct traffic. This is not a VPN kill switch. No automatic DNS server, adapter or Winsock resets.

History is bounded to about 8 MiB plus a final record, with minute-scale samples and transition/recovery records. Reports show daily sample proportions and UTC timestamps, not time-weighted uptime. Startup may also create a state record. Runtime data stays local. Review diagnostic output before sharing.

## Testing and building

```powershell
.\tests\Test-NetworkGuard.ps1
.\tests\Test-Package.ps1
.\build-package.ps1
```

Tests cover policy, simulated TUN transactions and real HTTP against a mock loopback controller, probe response/error/cache behavior, config migration, both languages, daily reports, UI construction, updates and package integrity. Live outage injection, live TUN mutations, actual service restart and broad long-duration compatibility testing remain outstanding.

MIT License.
