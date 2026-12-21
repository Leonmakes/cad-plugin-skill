@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
set "result=%ERRORLEVEL%"
pause
exit /b %result%
