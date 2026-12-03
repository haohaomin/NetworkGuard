# Changelog

## 1.0.0-rc.4 (prerelease)

- Replaced separate WPF settings/diagnostics/update dialogs and browser-first reports with a single integrated workspace.
- Added inline history trends and events, retained settings drafts, immediate per-user language/theme/notification preferences, and asynchronous read-only tools.
- Removed elevation from navigation; a fixed allowlisted policy helper requests UAC only when applying actual changes to protected settings. New high-risk options require an inline acknowledgement.
- Added revision-based safe-point policy reload, acknowledgement, atomic replacement and rollback; existing recovery cooldowns remain intact.
- Expanded navigation, draft, permission-boundary and four language/theme combination tests; updated installer allowlists.

## 1.0.0-rc.3 (prerelease)

- WPF/XAML dashboard, grouped settings, diagnostic and update windows with modern resource-driven styles.
- Instant light/dark/system themes, persisted as a user preference without restarting the watchdog; Windows high-contrast support.
- Native x64 EXE setup wizard with an embedded, allowlisted, SHA-256-verified ZIP and protected temporary extraction.
- Genuine MSI staging launcher for managed deployment; user activation remains interactive so the watchdog is never registered as SYSTEM.
- Upgrade requires fresh, version-matched guard and WPF tray heartbeats, and rolls back if startup verification fails.
- Added bilingual theme rendering tests, EXE integrity checks and MSI administrative extraction verification. All installers remain unsigned prereleases.

## 1.0.0-rc.2 (prerelease)

- Redesigned Windows dashboard, shield tray icon, grouped settings, diagnostic results and update dialogs.
- Simplified Chinese and English resource catalogs; system-language detection and explicit language selection. Localized status labels and notifications.
- Independent Google 204 probe with a configurable interval; strict TLS/status validation and explicit not-tested state. Default connectivity targets are Baidu and Example; migration preserves custom target lists.
- Localized HTML reports with daily sample trends and retained event history.
- Protected registered runtime-path support for upgrades after relocation; stronger registry/ACL checks and fallback preconditions.
- Added probe, migration, localization, UI and daily-report tests. Live destructive recovery remains opt-in and unvalidated.

## 1.0.0-rc.1 (prerelease)

- 0.3 roadmap: verified local controller integration, opt-in API DNS flush and TUN recovery/rollback transaction; mock controller HTTP tests.
- 0.4 roadmap: WinForms tray, dashboard, status notifications, graphical configuration and ordinary-privilege logon task.
- 0.5 roadmap: bounded persistent samples, state transitions, recovery events, HTML timeline and JSON reports.
- 1.0 roadmap: allowlisted release ZIP, SHA-256, setup launcher, backup/rollback of installation files and tasks, explicit update check and verified download.
- Stable release remains gated on real outage testing and broader long-term compatibility.

## 0.2.0

- Detailed diagnostics and per-session health samples.
- Conservative stopped Clash service recovery; running service restart opt-in.
- Persisted cooldowns and circuit breaker tests.
- Program Files installation, configuration migration and previous-version backup.
- Public safe defaults, bilingual documentation, MIT license and Windows CI.
