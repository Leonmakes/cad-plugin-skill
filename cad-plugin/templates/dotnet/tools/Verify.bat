@echo off
setlocal EnableExtensions DisableDelayedExpansion
set "ERRORLEVEL="
if not [%1]==[] goto :usage
set "PSModulePath=%SystemRoot%\System32\WindowsPowerShell\v1.0\Modules"
set "CadVerifyScript=%~dp0Verify.ps1"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "$ErrorActionPreference='Stop'; try { $ok = & $env:CadVerifyScript -PassThru; if ($LASTEXITCODE) { exit $LASTEXITCODE }; if ($ok -is [bool] -and $ok) { exit 0 }; exit 1 } catch [System.Management.Automation.PSSecurityException] { [Console]::Error.WriteLine($_.Exception.Message); exit 3 } catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }"
set "result=%ERRORLEVEL%"
if "%result%"=="3" goto :blocked
if not "%result%"=="0" echo Verification failed or incomplete. Do not load this package.
pause
exit /b %result%

:blocked
echo Policy blocked verification. Extracted files were NOT verified.
echo Ask your administrator for an approved or signed verification tool.
pause
exit /b 3

:usage
echo Double-click Verify.bat in the extracted folder. No arguments are supported.
pause
exit /b 1
