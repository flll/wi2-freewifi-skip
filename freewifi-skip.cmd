@echo off
rem wi2-freewifi-skip launcher
rem   Double-click               : visible console (logs, Ctrl+C to stop)
rem   freewifi-skip.cmd /hidden  : detached background process, no window
setlocal EnableExtensions
chcp 65001 >nul 2>&1

set "PS1=%~dp0freewifi-skip.ps1"
if not exist "%PS1%" goto :missing

set "PSEXE=powershell.exe"
where pwsh.exe >nul 2>&1
if not errorlevel 1 set "PSEXE=pwsh.exe"

if /I "%~1"=="/hidden" goto :hidden

title wi2-freewifi-skip
echo.
echo wi2-freewifi-skip: Wi2 onetap captive portal auto-consent
echo Stop: close this window or press Ctrl+C
echo.
%PSEXE% -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
set "EXITCODE=%ERRORLEVEL%"
echo.
echo Done. Press any key to close.
pause >nul
exit /b %EXITCODE%

:hidden
%PSEXE% -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%PSEXE%' -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','%PS1%') -WindowStyle Hidden"
exit /b %ERRORLEVEL%

:missing
echo ERROR: freewifi-skip.ps1 not found next to this launcher:
echo   %PS1%
pause
exit /b 1
