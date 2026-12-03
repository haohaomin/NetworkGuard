@echo off
setlocal
set "NG_SETUP_DIR=%~dp0"
echo NetworkGuard setup - review the included README and verify the release SHA256 first.
echo Fresh installs default to Monitor mode. Existing settings are preserved.
choice /C YN /N /M "Install or upgrade now? [Y/N] "
if errorlevel 2 exit /b 0
powershell.exe -NoProfile -Command "$p=Join-Path $env:NG_SETUP_DIR 'install.ps1'; $a='-NoProfile -ExecutionPolicy RemoteSigned -NoExit -File '+[char]34+$p+[char]34+' -Start'; Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList $a -Verb RunAs"
if errorlevel 1 pause
