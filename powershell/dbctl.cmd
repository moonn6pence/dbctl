@echo off
rem dbctl launcher for cmd.exe / PowerShell (bypasses execution policy for this run only)
setlocal
where pwsh >nul 2>nul
if %ERRORLEVEL%==0 (set "DBCTL_PS=pwsh") else (set "DBCTL_PS=powershell")
%DBCTL_PS% -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0dbctl.ps1" %*
exit /b %ERRORLEVEL%
