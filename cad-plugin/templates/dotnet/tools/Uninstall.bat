@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
set "SCRIPT=%~dp0uninstall.ps1"
cd /d "%TEMP%" || exit /b 1
setlocal EnableDelayedExpansion
rem Uninstall can remove this launcher. Capture the result before (goto)
rem ends the batch context, then return it without closing the calling shell.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "!SCRIPT!" & for %%r in (!ERRORLEVEL!) do (pause & (goto) 2>nul & "%SystemRoot%\System32\cmd.exe" /d /c exit %%r)
