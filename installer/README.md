# Windows installation artifacts

- **Setup.exe**: standalone x64 installer/upgrade wizard. Includes the release ZIP and its SHA-256, verifies exact allowlisted files, extracts into a random administrator-only Program Files staging folder, and runs the guarded install script as the interactive administrator. New installations default to Monitor; existing settings, registered protected runtime location, and history are retained. Setup requests UAC. It does not download or execute remote code.
- **Launcher.msi**: Windows Installer package for enterprise staging. Installs the unsigned setup launcher to Program Files and a Start menu shortcut. It deliberately does not create per-user NetworkGuard tasks as SYSTEM. After MSI installation, the signed-in intended user must run **NetworkGuard Setup** to activate/upgrade the watchdog. Removing the MSI removes its launcher only; stop/remove the actual watchdog with its uninstall script first if desired.
- **ZIP**: existing portable script-based installation flow remains supported.

All artifacts are unsigned prereleases; compare the SHA-256 file with the release and review the source. Internal hashes detect corruption but are not an independent publisher signature. Do not bypass Windows security warnings for an untrusted copy.

## Build (Windows x64, administrator PowerShell)

The .NET Framework C# compiler is included on supported Windows systems. WiX 5.0.2 is a build-only dependency. To install it locally rather than globally:

```powershell
dotnet tool install wix --version 5.0.2 --tool-path .\dist\tools\wix --source https://api.nuget.org/v3/index.json
.\build-installers.ps1
```

The preview MSI version uses 0.99.RC_NUMBER so the final 1.0.0 sorts above the candidate packages. To build only the EXE, pass -SkipMsi.

```powershell
.\tests\Test-Installers.ps1
```

The tests validate the EXE payload without installing, check MSI metadata, and perform an administrative extraction into a temporary directory rather than registering another installation. On a suitable test machine, Setup.exe can be exercised interactively. Explicit `--install [--language zh-CN|en-US|auto]` runs a noninteractive installation with the same protection and no new risky recovery opt-in.
